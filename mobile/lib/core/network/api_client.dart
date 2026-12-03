import 'dart:async';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import 'api_exception.dart';

/// Returns the current Firebase ID token (refreshed when [forceRefresh] is true).
typedef TokenGetter = Future<String?> Function({bool forceRefresh});

/// Thin wrapper over Dio: base URL, timeouts, auth header, safe retries and
/// error normalisation. Repositories depend on this, never on Dio directly.
class ApiClient {
  ApiClient({required String baseUrl, required TokenGetter getToken, Dio? dio})
    : _dio = dio ?? Dio() {
    _dio.options
      ..baseUrl = '$baseUrl/api/v1'
      ..connectTimeout = const Duration(seconds: 10)
      ..sendTimeout = const Duration(seconds: 20)
      ..receiveTimeout = const Duration(seconds: 20)
      ..headers = {'Accept': 'application/json'};
    _dio.interceptors.addAll([AuthInterceptor(getToken, _dio), RetryInterceptor(_dio)]);
  }

  final Dio _dio;
  Dio get dio => _dio;

  Future<T> get<T>(String path, {Map<String, dynamic>? query}) =>
      _send(() => _dio.get<T>(path, queryParameters: _clean(query)));

  Future<T> post<T>(String path, {Object? body, Map<String, String>? headers}) =>
      _send(() => _dio.post<T>(path, data: body, options: Options(headers: headers)));

  Future<T> put<T>(String path, {Object? body}) => _send(() => _dio.put<T>(path, data: body));

  Future<T> patch<T>(String path, {Object? body}) => _send(() => _dio.patch<T>(path, data: body));

  Future<T> delete<T>(String path) => _send(() => _dio.delete<T>(path));

  Future<T> _send<T>(Future<Response<T>> Function() request) async {
    try {
      final res = await request();
      return res.data as T;
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    }
  }

  static Map<String, dynamic>? _clean(Map<String, dynamic>? q) =>
      q == null ? null : (Map.of(q)..removeWhere((_, v) => v == null || (v is String && v.isEmpty)));
}

/// Adds `Authorization: Bearer <Firebase ID token>`. On a 401 it forces a token
/// refresh and replays the request once (tokens expire after an hour).
class AuthInterceptor extends Interceptor {
  AuthInterceptor(this._getToken, this._dio);
  final TokenGetter _getToken;
  final Dio _dio;

  @override
  Future<void> onRequest(RequestOptions options, RequestInterceptorHandler handler) async {
    // A replay after 401 already carries the freshly refreshed token — don't overwrite it.
    if (options.extra['authRetried'] == true) return handler.next(options);
    final token = await _getToken();
    if (token != null) options.headers['Authorization'] = 'Bearer $token';
    handler.next(options);
  }

  @override
  Future<void> onError(DioException err, ErrorInterceptorHandler handler) async {
    final opts = err.requestOptions;
    if (err.response?.statusCode == 401 && opts.extra['authRetried'] != true) {
      final token = await _getToken(forceRefresh: true);
      if (token != null) {
        opts.extra['authRetried'] = true;
        opts.headers['Authorization'] = 'Bearer $token';
        try {
          return handler.resolve(await _dio.fetch<dynamic>(opts));
        } on DioException catch (e) {
          return handler.next(e);
        }
      }
    }
    handler.next(err);
  }
}

/// Retries transient failures (network errors, timeouts, 502/503/504) with
/// exponential backoff — but only for requests that are safe to repeat:
/// GET/PUT/DELETE (idempotent by definition) and POSTs carrying an Idempotency-Key.
class RetryInterceptor extends Interceptor {
  RetryInterceptor(this._dio, {this.maxRetries = 2});
  final Dio _dio;
  final int maxRetries;

  static bool _isSafe(RequestOptions o) =>
      const {'GET', 'PUT', 'DELETE', 'HEAD'}.contains(o.method) || o.headers.containsKey('Idempotency-Key');

  static bool _isTransient(DioException e) =>
      e.type == DioExceptionType.connectionError ||
      e.type == DioExceptionType.connectionTimeout ||
      e.type == DioExceptionType.receiveTimeout ||
      const {502, 503, 504}.contains(e.response?.statusCode);

  @override
  Future<void> onError(DioException err, ErrorInterceptorHandler handler) async {
    final opts = err.requestOptions;
    final attempt = (opts.extra['retryAttempt'] as int?) ?? 0;
    if (attempt < maxRetries && _isSafe(opts) && _isTransient(err)) {
      final delay = Duration(milliseconds: 400 * pow(2, attempt).toInt());
      if (kDebugMode) debugPrint('retrying ${opts.method} ${opts.path} in ${delay.inMilliseconds}ms');
      await Future<void>.delayed(delay);
      opts.extra['retryAttempt'] = attempt + 1;
      try {
        return handler.resolve(await _dio.fetch<dynamic>(opts));
      } on DioException catch (e) {
        return handler.next(e);
      }
    }
    handler.next(err);
  }
}
