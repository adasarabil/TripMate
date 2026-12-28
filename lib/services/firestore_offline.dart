import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart' show FirebaseException;

import 'service_exception.dart';

/// Waits for the server to confirm [write], but at most [wait].
///
/// Without a connection Firestore stores a write in its local cache right
/// away, but the returned future only completes once the server answers, so a
/// form awaiting it would load forever. After [wait] the write counts as
/// saved: it stays in Firestore's queue and is sent when the connection is
/// back. An error that arrives earlier is still thrown; a later rejection
/// makes Firestore undo the local change, which the live listeners show.
Future<void> sendOrQueue(
  Future<void> write, {
  Duration wait = const Duration(seconds: 3),
}) => write.timeout(wait, onTimeout: () {});

/// Runs [request], which only makes sense with an answer from the server, for
/// example checking an invite code. Throws a clear message instead of waiting
/// forever when there is no connection.
Future<T> requireServer<T>(
  Future<T> Function() request, {
  Duration wait = const Duration(seconds: 10),
}) async {
  try {
    return await request().timeout(wait);
  } on TimeoutException catch (error) {
    throw offlineException(error);
  } on FirebaseException catch (error) {
    if (error.code == 'unavailable') throw offlineException(error);
    rethrow;
  }
}

DataServiceException offlineException([Object? cause]) => DataServiceException(
  'This needs an internet connection. Connect and try again.',
  code: 'unavailable',
  cause: cause,
);
