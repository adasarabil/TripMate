import 'package:cloud_firestore/cloud_firestore.dart' show FirebaseException;

/// Exception thrown by data services when a backend read or write fails.
class DataServiceException implements Exception {
  const DataServiceException(this.message, {this.code, this.cause});

  final String message;
  final String? code;
  final Object? cause;

  @override
  String toString() => code == null
      ? 'DataServiceException: $message'
      : 'DataServiceException($code): $message';
}

/// Exception thrown by authentication services when sign-in, sign-up, or
/// session actions fail.
class AuthFailureException implements Exception {
  const AuthFailureException(this.message, {this.code, this.cause});

  final String message;
  final String? code;
  final Object? cause;

  @override
  String toString() => code == null
      ? 'AuthFailureException: $message'
      : 'AuthFailureException($code): $message';
}

/// Maps Firestore and unexpected errors into a user-facing
/// [DataServiceException].
DataServiceException mapFirestoreException(
  Object error, {
  String fallback = 'Could not sync with server. Please try again.',
}) {
  if (error is DataServiceException) return error;

  if (error is FirebaseException) {
    final normalizedCode = error.code.trim().toLowerCase();
    final message = switch (normalizedCode) {
      'permission-denied' =>
        'You do not have permission to perform this action.',
      'unavailable' => 'Service is temporarily unavailable. Check your connection and try again.',
      'deadline-exceeded' =>
        'The request timed out. Check your connection and try again.',
      'not-found' => 'The requested record could not be found.',
      'unauthenticated' => 'Please sign in to continue.',
      'already-exists' => 'This record already exists.',
      'aborted' =>
        'The update conflicted with another change. Please try again.',
      'resource-exhausted' =>
        'Too many requests right now. Please try again in a moment.',
      'cancelled' => 'The operation was cancelled.',
      'failed-precondition' =>
        'The operation could not be completed in the current state.',
      'invalid-argument' =>
        'Invalid data was provided. Please check your input.',
      _ => fallback,
    };
    return DataServiceException(
      message,
      code: normalizedCode.isEmpty ? null : normalizedCode,
      cause: error,
    );
  }

  return DataServiceException(fallback, cause: error);
}
