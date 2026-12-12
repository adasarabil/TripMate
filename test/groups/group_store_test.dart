import 'package:flutter_test/flutter_test.dart';
import 'package:tripmate/data/group_store.dart';
import 'package:tripmate/data/user_store.dart';
import 'package:tripmate/services/service_exception.dart';

import '../helpers/fake_group_service.dart';
import '../helpers/fake_user_service.dart';

/// Lets the group stream deliver its next snapshot.
Future<void> _settle() => Future<void>.delayed(Duration.zero);

void main() {
  late FakeGroupService service;
  late GroupStore store;

  Future<GroupStore> bound({UserStore? userStore}) async {
    store = GroupStore(service: service, userStore: userStore)..bindUser('ada');
    await _settle();
    return store;
  }

  setUp(() => service = FakeGroupService.seeded());
  tearDown(() async {
    store.dispose();
    await service.dispose();
  });

  test('lists the groups of the bound user, not the reserved one', () async {
    store = GroupStore(service: service);
    expect(store.currentUserId, isNull);
    expect(store.visibleGroups, isEmpty);

    store.bindUser('ada');
    expect(store.isLoading, isTrue);
    await _settle();
    expect(store.isLoading, isFalse);
    expect(store.visibleGroups.map((g) => g.id), [
      'interrail-gang',
      'weekend-izmir',
      'balkan-tour',
    ]);
    expect(store.byId('cappadocia-crew'), isNull);
  });

  test(
    'without a service it shows the sample groups for the demo user',
    () async {
      store = GroupStore();
      expect(store.currentUserId, GroupStore.demoUserId);
      await _settle();
      expect(store.visibleGroups, hasLength(3));
    },
  );

  test('bindUser is idempotent and clear empties the list', () async {
    await bound();
    var notified = 0;
    store.addListener(() => notified++);
    store.bindUser('ada');
    expect(notified, 0);

    store.clear();
    expect(store.currentUserId, isNull);
    expect(store.visibleGroups, isEmpty);
  });

  test('a load error is shown and retry loads again', () async {
    service.error = const DataServiceException('offline');
    await bound();
    expect(store.errorMessage, 'offline');
    expect(store.isLoading, isFalse);

    service.error = null;
    store.retry();
    await _settle();
    expect(store.errorMessage, isNull);
    expect(store.visibleGroups, hasLength(3));
  });

  test('invite codes and usernames are normalized', () {
    store = GroupStore(service: service);
    expect(GroupStore.normalizeCode('  trp-7m2q '), 'TRP-7M2Q');
    expect(GroupStore.normalizeUsername(' @DemoElif '), 'demoelif');
    expect(GroupStore.normalizeUsername('@'), '');
  });

  test(
    'join adds the user and their trips once, rejects unknown codes',
    () async {
      await bound();
      expect(await store.joinWithCode('TRP-0000'), (JoinResult.notFound, null));

      expect(await store.joinWithCode(' trp-7m2q'), (
        JoinResult.joined,
        'cappadocia-crew',
      ));
      expect(store.byId('cappadocia-crew')!.memberIds, ['naz', 'ata', 'ada']);
      expect(store.isVisible('cappadocia-crew'), isTrue);

      expect(await store.joinWithCode('TRP-7M2Q'), (
        JoinResult.alreadyMember,
        'cappadocia-crew',
      ));
      expect(service.groups['cappadocia-crew']!.memberIds, hasLength(3));
    },
  );

  test('leaving hides a group but keeps it for history and re-join', () async {
    await bound();
    await store.leaveGroup('interrail-gang');
    expect(
      store.visibleGroups.map((g) => g.id),
      isNot(contains('interrail-gang')),
    );
    expect(store.byId('interrail-gang')!.memberIds, hasLength(5));

    expect((await store.joinWithCode('TRP-4K9X')).$1, JoinResult.joined);
    expect(store.isVisible('interrail-gang'), isTrue);
    expect(store.byId('interrail-gang')!.memberIds, hasLength(5));
  });

  test('username invite handles empty, unknown, member and success', () async {
    await bound();
    const id = 'interrail-gang';
    expect(await store.inviteByUsername(id, '  '), InviteResult.empty);
    expect(
      await store.inviteByUsername(id, '@nobody'),
      InviteResult.unknownUser,
    );
    expect(
      await store.inviteByUsername(id, '@nazzagli'),
      InviteResult.alreadyMember,
    );
    expect(await store.inviteByUsername(id, '@DemoElif'), InviteResult.added);
    expect(store.byId(id)!.memberIds.last, 'demo-elif');
    expect(service.tripMemberIds['interrail-summer'], contains('demo-elif'));
    expect(
      await store.inviteByUsername(id, 'demoelif'),
      InviteResult.alreadyMember,
    );
    expect(
      await store.inviteByUsername('missing', 'demoelif'),
      InviteResult.unknownGroup,
    );
  });

  test('username invite looks users up through UserStore when given', () async {
    final users = UserStore(FakeUserService.seeded());
    await bound(userStore: users);
    expect(
      await store.inviteByUsername('weekend-izmir', 'demoelif'),
      InviteResult.added,
    );
    expect(users.byId('demo-elif'), isNotNull);
    expect(users.firstNameOf('naz'), 'Naz');
  });

  test('owner cannot be removed, other members can', () async {
    await bound();
    expect(await store.removeMember('interrail-gang', 'ada'), isFalse);
    expect(await store.removeMember('interrail-gang', 'naz'), isTrue);
    expect(store.byId('interrail-gang')!.memberIds, isNot(contains('naz')));
    expect(service.tripMemberIds['interrail-summer'], isNot(contains('naz')));
    expect(await store.removeMember('interrail-gang', 'naz'), isFalse);
  });

  test(
    'create group trims, makes the user owner and unique IDs/codes',
    () async {
      await bound();
      expect(() => store.createGroup('   '), throwsArgumentError);
      final first = await store.createGroup('  Ski Trip ');
      final second = await store.createGroup('Ski Trip');
      expect(first, isNot(second));
      final group = store.byId(first)!;
      expect(group.name, 'Ski Trip');
      expect(group.ownerId, 'ada');
      expect(group.memberIds, ['ada']);
      expect(group.inviteCode, isNot(store.byId(second)!.inviteCode));
      expect(
        store.visibleGroups.map((g) => g.id),
        containsAll([first, second]),
      );
    },
  );

  test('failed writes reach the caller and change nothing', () async {
    await bound();
    service.error = const DataServiceException('Could not join the group.');
    await expectLater(
      store.joinWithCode('TRP-7M2Q'),
      throwsA(isA<DataServiceException>()),
    );
    await expectLater(
      store.createGroup('Ski Trip'),
      throwsA(isA<DataServiceException>()),
    );
    expect(store.visibleGroups, hasLength(3));
  });

  test('writes need a bound user', () async {
    store = GroupStore(service: service);
    await expectLater(
      store.createGroup('Ski Trip'),
      throwsA(
        isA<DataServiceException>().having(
          (e) => e.code,
          'code',
          'unauthenticated',
        ),
      ),
    );
  });
}
