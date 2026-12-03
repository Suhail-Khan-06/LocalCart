import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:localcart/core/network/api_client.dart';
import 'package:localcart/core/network/api_exception.dart';

/// Scripted HTTP adapter: returns queued responses and records requests (no network).
class FakeAdapter implements HttpClientAdapter {
  final List<Object> queue = []; // ResponseBody or DioExceptionType
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    requests.add(options);
    final next = queue.removeAt(0);
    if (next is DioExceptionType) throw DioException(requestOptions: options, type: next);
    return next as ResponseBody;
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody json(int status, Object body) =>
    ResponseBody.fromString(jsonEncode(body), status, headers: {Headers.contentTypeHeader: ['application/json']});

void main() {
  late FakeAdapter adapter;
  late List<bool> tokenRefreshes;

  ApiClient client() {
    final dio = Dio()..httpClientAdapter = adapter;
    return ApiClient(
      baseUrl: 'http://api.test',
      dio: dio,
      getToken: ({bool forceRefresh = false}) async {
        tokenRefreshes.add(forceRefresh);
        return forceRefresh ? 'fresh-token' : 'old-token';
      },
    );
  }

  setUp(() {
    adapter = FakeAdapter();
    tokenRefreshes = [];
  });

  test('sends the Firebase ID token as a bearer header', () async {
    adapter.queue.add(json(200, {'ok': true}));
    await client().get<Map<String, dynamic>>('/me');
    expect(adapter.requests.single.headers['Authorization'], 'Bearer old-token');
    expect(adapter.requests.single.uri.toString(), 'http://api.test/api/v1/me');
  });

  test('maps the backend error envelope to ApiException', () async {
    adapter.queue.add(json(409, {
      'error': {'code': 'INSUFFICIENT_STOCK', 'message': 'Only 2 left', 'details': {'available': 2}},
    }));
    final future = client().post<Map<String, dynamic>>('/orders', body: {});
    await expectLater(
      future,
      throwsA(isA<ApiException>().having((e) => e.code, 'code', 'INSUFFICIENT_STOCK').having((e) => e.statusCode, 'status', 409)),
    );
  });

  test('refreshes an expired token once on 401 and replays the request', () async {
    adapter.queue.addAll([json(401, {'error': {'code': 'INVALID_TOKEN', 'message': 'expired'}}), json(200, {'ok': true})]);
    final res = await client().get<Map<String, dynamic>>('/me');
    expect(res['ok'], true);
    expect(adapter.requests.last.headers['Authorization'], 'Bearer fresh-token');
    expect(tokenRefreshes, contains(true));
  });

  test('retries a GET after a transient connection error', () async {
    adapter.queue.addAll([DioExceptionType.connectionError, json(200, {'data': []})]);
    final res = await client().get<Map<String, dynamic>>('/products');
    expect(res['data'], isEmpty);
    expect(adapter.requests, hasLength(2));
  });

  test('never retries a plain POST (not idempotent) — avoids duplicate side effects', () async {
    adapter.queue.add(DioExceptionType.connectionError);
    await expectLater(client().post<Object?>('/orders/1/cancel'), throwsA(isA<ApiException>().having((e) => e.isNetwork, 'isNetwork', true)));
    expect(adapter.requests, hasLength(1));
  });

  test('retries a POST that carries an Idempotency-Key', () async {
    adapter.queue.addAll([DioExceptionType.connectionTimeout, json(201, {'data': {'id': 'o1'}})]);
    final res = await client().post<Map<String, dynamic>>('/orders', body: {}, headers: {'Idempotency-Key': 'k1'});
    expect((res['data'] as Map)['id'], 'o1');
    expect(adapter.requests, hasLength(2));
    expect(adapter.requests.every((r) => r.headers['Idempotency-Key'] == 'k1'), isTrue);
  });
}
