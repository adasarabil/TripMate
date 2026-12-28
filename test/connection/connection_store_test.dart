import 'package:flutter_test/flutter_test.dart';
import 'package:tripmate/data/connection_store.dart';

import '../helpers/fake_connection_service.dart';

// testWidgets runs on a fake clock, so `tester.pump(duration)` moves time
// forward without waiting for real.
void main() {
  late FakeConnectionService service;
  late ConnectionStore store;

  setUp(() {
    service = FakeConnectionService();
    store = ConnectionStore(
      service: service,
      offlineDelay: const Duration(seconds: 3),
    );
  });

  tearDown(() => store.dispose());

  testWidgets('starts online and watches the bound user', (tester) async {
    store.bindUser('u1');
    await tester.pump();

    expect(store.status, ConnectionStatus.online);
    expect(service.watchedUids, ['u1']);
  });

  testWidgets('binding the same user twice keeps one listener', (
    tester,
  ) async {
    store.bindUser('u1');
    store.bindUser('u1');
    await tester.pump();

    expect(service.watchedUids, ['u1']);
  });

  testWidgets('a short cache-only moment does not show offline', (
    tester,
  ) async {
    store.bindUser('u1');
    await tester.pump();

    service.setOnline(false);
    await tester.pump(const Duration(seconds: 1));
    service.setOnline(true);
    await tester.pump(const Duration(seconds: 5));

    expect(store.status, ConnectionStatus.online);
  });

  testWidgets('goes offline after the delay', (tester) async {
    store.bindUser('u1');
    await tester.pump();

    service.setOnline(false);
    await tester.pump(const Duration(seconds: 2));
    expect(store.isOffline, isFalse);

    await tester.pump(const Duration(seconds: 1));
    expect(store.isOffline, isTrue);
  });

  testWidgets('syncs queued writes when the connection returns', (
    tester,
  ) async {
    store.bindUser('u1');
    await tester.pump();
    service.setOnline(false);
    await tester.pump(const Duration(seconds: 3));

    service.holdPendingWrites();
    service.setOnline(true);
    await tester.pump();
    expect(store.isSyncing, isTrue);

    service.finishPendingWrites();
    await tester.pump();
    expect(store.status, ConnectionStatus.online);
  });

  testWidgets('clear stops watching and resets to online', (tester) async {
    store.bindUser('u1');
    await tester.pump();
    service.setOnline(false);
    await tester.pump(const Duration(seconds: 3));
    expect(store.isOffline, isTrue);

    store.clear();
    expect(store.status, ConnectionStatus.online);

    service.setOnline(true);
    service.setOnline(false);
    await tester.pump(const Duration(seconds: 5));
    expect(store.status, ConnectionStatus.online);
  });

  testWidgets('remembers when the server was last reached', (tester) async {
    final lostAt = DateTime(2027, 7, 1, 14, 5);
    final timed = ConnectionStore(service: service, now: () => lostAt);
    addTearDown(timed.dispose);
    timed.bindUser('u1');
    await tester.pump();
    expect(timed.lastOnlineAt, isNull);

    service.setOnline(false);
    await tester.pump(const Duration(seconds: 3));
    expect(timed.lastOnlineAt, lostAt);

    service.setOnline(true);
    await tester.pump();
    expect(timed.lastOnlineAt, isNull);
  });
}
