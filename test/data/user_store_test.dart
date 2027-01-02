import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:tripmate/data/user_store.dart';
import 'package:tripmate/models/app_user.dart';
import 'package:tripmate/services/service_exception.dart';

import '../helpers/fake_user_service.dart';

void main() {
  test('names are unknown until profiles are loaded', () async {
    final store = UserStore(FakeUserService.seeded());
    expect(store.byId('naz'), isNull);
    expect(store.firstNameOf('naz'), 'Former member');

    await store.ensureLoaded(['naz', 'ata']);
    expect(store.firstNameOf('naz'), 'Naz');
    expect(store.byId('ata')?.username, isNotEmpty);
    expect(store.isLoading, isFalse);
  });

  test(
    'unknown IDs keep the fallback name and are not fetched again',
    () async {
      final service = FakeUserService.seeded();
      final store = UserStore(service);

      await store.ensureLoaded(['deleted-user']);
      expect(store.firstNameOf('deleted-user'), 'Former member');
      expect(store.firstNameOf('deleted-user', fallback: '?'), '?');

      service.readError = StateError('should not be called');
      await store.ensureLoaded(['deleted-user', '']);
      expect(store.errorMessage, isNull);
    },
  );

  test('a failed load sets a readable error message', () async {
    final service = FakeUserService.seeded()
      ..readError = const DataServiceException('offline');
    final store = UserStore(service);

    await store.ensureLoaded(['naz']);
    expect(store.errorMessage, 'offline');
    expect(store.isLoading, isFalse);

    service.readError = null;
    await store.ensureLoaded(['naz']);
    expect(store.errorMessage, isNull);
    expect(store.firstNameOf('naz'), 'Naz');
  });

  test('findByUsername caches the user it finds', () async {
    final store = UserStore(FakeUserService.seeded());
    final user = await store.findByUsername('@AdaSarabil ');
    expect(user?.id, 'ada');
    expect(store.byId('ada'), same(user));
    expect(await store.findByUsername('nobody'), isNull);
  });

  test('putUser and clear update listeners', () {
    final store = UserStore(FakeUserService());
    var notified = 0;
    store.addListener(() => notified++);

    store.putUser(
      const AppUser(
        id: 'u1',
        username: 'deniz',
        displayName: 'Deniz Kaya',
        email: 'deniz@example.com',
        defaultCurrencyCode: 'EUR',
      ),
    );
    expect(store.firstNameOf('u1'), 'Deniz');

    store.clear();
    expect(store.byId('u1'), isNull);
    expect(notified, 2);
  });

  test('a load still running at logout does not refill the cache', () async {
    final service = _SlowUserService();
    final store = UserStore(service);

    final load = store.ensureLoaded(['naz']);
    expect(store.isLoading, isTrue);
    store.clear();
    expect(store.isLoading, isFalse);

    service.reply.complete();
    await load;
    expect(store.byId('naz'), isNull);
    expect(store.isLoading, isFalse);

    // The next user's own load still works.
    service.reply = Completer<void>()..complete();
    await store.ensureLoaded(['ata']);
    expect(store.firstNameOf('ata'), 'Ata');
  });
}

/// Answers profile lookups only when [reply] completes.
class _SlowUserService extends FakeUserService {
  _SlowUserService()
    : super(initialUsers: FakeUserService.seeded().users.values);

  Completer<void> reply = Completer<void>();

  @override
  Future<List<AppUser>> getUsersByIds(List<String> uids) async {
    await reply.future;
    return super.getUsersByIds(uids);
  }
}
