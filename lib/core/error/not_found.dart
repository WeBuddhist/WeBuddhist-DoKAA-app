import 'package:dio/dio.dart';
import 'package:flutter_pecha/core/error/exceptions.dart';

/// [error] says the thing asked for does not exist: a [NotFoundException],
/// or a 404 from the server. Any other failure (offline, timeout, 5xx) is
/// not "not found", so callers can tell a gone text from an unreachable one.
bool isNotFoundError(Object error) =>
    error is NotFoundException ||
    (error is DioException && error.response?.statusCode == 404);
