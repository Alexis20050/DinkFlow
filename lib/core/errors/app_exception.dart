import 'dart:io';

import 'package:supabase_flutter/supabase_flutter.dart';

sealed class AppException implements Exception {
  const AppException(this.message, {this.isRetryable = false});

  final String message;
  final bool isRetryable;

  @override
  String toString() => message;
}

class NetworkException extends AppException {
  const NetworkException([
    super.message = 'Unable to reach the server. Check your internet connection and try again.',
  ]) : super(isRetryable: true);
}

class UnauthorizedException extends AppException {
  const UnauthorizedException([
    super.message = 'Your organizer session has expired or is not authorized.',
  ]);
}

class ValidationException extends AppException {
  const ValidationException(super.message);
}

class ConflictException extends AppException {
  const ConflictException(super.message);
}

class UnknownAppException extends AppException {
  const UnknownAppException([
    super.message = 'An unexpected error occurred. Please try again.',
  ]) : super(isRetryable: true);
}

class ErrorMapper {
  const ErrorMapper._();

  static AppException map(Object error) {
    if (error is AppException) return error;

    if (error is SocketException) {
      return const NetworkException();
    }

    if (error is AuthException) {
      final msg = error.message.toLowerCase();
      if (msg.contains('invalid login credentials')) {
        return const UnauthorizedException('Invalid email or password.');
      }
      if (msg.contains('network') || msg.contains('socket') || msg.contains('timeout')) {
        return const NetworkException();
      }
      return UnauthorizedException(error.message);
    }

    if (error is PostgrestException) {
      if (error.code == '42501') {
        return const UnauthorizedException(
          'Access denied. Only an authorized organizer can perform this action.',
        );
      }
      if (error.code == '23505') {
        return const ConflictException('This record already exists or was already submitted.');
      }
      if (error.code == 'P0001' || error.message.isNotEmpty) {
        return ValidationException(error.message);
      }
      return const UnknownAppException();
    }

    final text = error.toString().toLowerCase();
    if (text.contains('socketexception') ||
        text.contains('clientexception') ||
        text.contains('failed host lookup') ||
        text.contains('timed out')) {
      return const NetworkException();
    }

    return UnknownAppException(error.toString());
  }
}
