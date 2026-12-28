import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart' show FirebaseException;
import 'package:flutter_test/flutter_test.dart';
import 'package:tripmate/services/firestore_offline.dart';
import 'package:tripmate/services/service_exception.dart';

const _short = Duration(milliseconds: 20);

final _isOffline = throwsA(
  isA<DataServiceException>()
      .having((e) => e.code, 'code', 'unavailable')
      .having((e) => e.message, 'message', contains('internet connection')),
);

void main() {
  test('a write the server never confirms counts as queued', () async {
    final write = Completer<void>();
    await sendOrQueue(write.future, wait: _short);

    // A rejection after that must not surface as an unhandled error.
    write.completeError(StateError('rejected later'));
    await Future<void>.delayed(Duration.zero);
  });

  test('a write that is rejected right away still throws', () async {
    await expectLater(
      sendOrQueue(Future.error(StateError('rejected'))),
      throwsStateError,
    );
  });

  test('a request that needs the server gives up with a message', () async {
    await expectLater(
      requireServer(() => Completer<int>().future, wait: _short),
      _isOffline,
    );
    await expectLater(
      requireServer<int>(
        () async => throw FirebaseException(
          plugin: 'cloud_firestore',
          code: 'unavailable',
        ),
      ),
      _isOffline,
    );
  });

  test('answers and other errors of the server pass through', () async {
    expect(await requireServer(() async => 7), 7);
    await expectLater(
      requireServer<int>(
        () async => throw FirebaseException(
          plugin: 'cloud_firestore',
          code: 'permission-denied',
        ),
      ),
      throwsA(isA<FirebaseException>()),
    );
  });
}
