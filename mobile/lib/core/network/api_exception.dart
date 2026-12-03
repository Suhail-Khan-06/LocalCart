import 'package:dio/dio.dart';

/// A failed API call, normalised from the backend's `{ error: { code, message } }`
/// envelope or from a network-level failure.
class ApiException implements Exception {
  const ApiException({required this.code, required this.message, this.statusCode, this.details});

  final String code;
  final String message;
  final int? statusCode;
  final Object? details;

  bool get isNetwork => code == 'NETWORK_ERROR' || code == 'TIMEOUT';
  bool get isUnauthorized => statusCode == 401;
  bool get isNotFound => statusCode == 404;

  /// Per-field validation messages from a 400 VALIDATION_ERROR (`details.fields[{path, message}]`).
  Map<String, String> get fieldErrors {
    final d = details;
    if (d is! Map || d['fields'] is! List) return const {};
    return {
      for (final f in (d['fields'] as List).whereType<Map<dynamic, dynamic>>())
        if (f['path'] is String && f['message'] is String) f['path'] as String: f['message'] as String,
    };
  }

  factory ApiException.fromDio(DioException e) {
    switch (e.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
        return const ApiException(code: 'TIMEOUT', message: 'The server is taking too long to respond. Please try again.');
      case DioExceptionType.connectionError:
        return const ApiException(code: 'NETWORK_ERROR', message: 'Can\'t reach LocalCart. Check your connection and try again.');
      case DioExceptionType.cancel:
        return const ApiException(code: 'CANCELLED', message: 'Request cancelled');
      default:
        break;
    }
    final response = e.response;
    final data = response?.data;
    if (data is Map && data['error'] is Map) {
      final err = data['error'] as Map;
      return ApiException(
        code: (err['code'] as String?) ?? 'UNKNOWN',
        message: (err['message'] as String?) ?? 'Something went wrong',
        statusCode: response?.statusCode,
        details: err['details'],
      );
    }
    return ApiException(
      code: 'HTTP_${response?.statusCode ?? 0}',
      message: 'Something went wrong. Please try again.',
      statusCode: response?.statusCode,
    );
  }

  @override
  String toString() => 'ApiException($code, $statusCode): $message';
}

/// User-facing message for any error thrown in the app.
String errorMessage(Object error) {
  if (error is ApiException) return error.message;
  return 'Something went wrong. Please try again.';
}
