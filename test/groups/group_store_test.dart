import 'package:flutter_test/flutter_test.dart';
import 'package:tripmate/data/group_store.dart';
import 'package:tripmate/data/user_store.dart';
import 'package:tripmate/models/group_activity.dart';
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

  test('the owner cannot leave until someone else owns the group', () async {
    await bound();
    await expectLater(
      store.leaveGroup('interrail-gang'),
      throwsA(
        isA<DataServiceException>().having(
          (e) => e.code,
          'code',
          'failed-precondition',
        ),
      ),
    );
    expect(store.isVisible('interrail-gang'), isTrue);
    expect(service.groups['interrail-gang']!.hiddenByUserIds, isEmpty);

    expect(await store.transferOwnership('interrail-gang', 'naz'), isTrue);
    await store.leaveGroup('interrail-gang');
    expect(store.isVisible('interrail-gang'), isFalse);
  });

  test('leaving hides a group but keeps it for history and re-join', () async {
    await bound();
    await store.transferOwnership('interrail-gang', 'naz');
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

  test('inviting someone who left the group brings it back for them', () async {
    await service.leaveGroup('interrail-gang', 'naz');
    await bound();
    expect(store.byId('interrail-gang')!.hiddenByUserIds, ['naz']);

    expect(
      await store.inviteByUsername('interrail-gang', '@nazzagli'),
      InviteResult.added,
    );
    final group = service.groups['interrail-gang']!;
    expect(group.isVisibleTo('naz'), isTrue);
    expect(group.memberIds.where((id) => id == 'naz'), hasLength(1));
    expect(
      await store.inviteByUsername('interrail-gang', '@nazzagli'),
      InviteResult.alreadyMember,
    );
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

  test('group names longer than the rules allow are refused', () async {
    await bound();
    final writes = service.writeCount;
    expect(() => store.createGroup('x' * 101), throwsArgumentError);
    expect(() => store.createGroup('🏖️' * 34), throwsArgumentError);
    expect(
      () => store.updateGroupDetails('interrail-gang', name: 'x' * 101),
      throwsArgumentError,
    );
    expect(service.writeCount, writes);

    final id = await store.createGroup('  ${'x' * 100}  ');
    expect(store.byId(id)!.name, 'x' * 100);
  });

  test('a member who does not own the group cannot remove others', () async {
    store = GroupStore(service: service)..bindUser('naz');
    await _settle();
    final writes = service.writeCount;
    expect(await store.removeMember('interrail-gang', 'ata'), isFalse);
    expect(service.writeCount, writes);
    expect(service.groups['interrail-gang']!.memberIds, contains('ata'));
    expect(service.tripMemberIds['interrail-summer'], contains('ata'));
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

  group('activity feed', () {
    const groupId = 'interrail-gang';

    List<GroupActivityType> types() =>
        store.activityOf(groupId).map((entry) => entry.type).toList();

    test('loads the sample feed newest first', () async {
      await bound();
      store.watchActivity(groupId);
      expect(store.isActivityLoading(groupId), isTrue);
      await _settle();
      expect(store.isActivityLoading(groupId), isFalse);
      expect(types().last, GroupActivityType.created);
      expect(types().where((t) => t == GroupActivityType.joined), hasLength(4));
      store.stopWatchingActivity(groupId);
    });

    test('group actions add entries by the current user', () async {
      await bound();
      store.watchActivity(groupId);
      await _settle();

      await store.inviteByUsername(groupId, 'demoelif');
      await _settle();
      var latest = store.activityOf(groupId).first;
      expect(latest.type, GroupActivityType.memberAdded);
      expect(latest.actorId, 'ada');
      expect(latest.targetUserId, 'demo-elif');

      await store.removeMember(groupId, 'naz');
      await _settle();
      latest = store.activityOf(groupId).first;
      expect(latest.type, GroupActivityType.memberRemoved);
      expect(latest.targetUserId, 'naz');

      await store.transferOwnership(groupId, 'ata');
      await store.leaveGroup(groupId);
      await _settle();
      expect(types().first, GroupActivityType.left);
      store.stopWatchingActivity(groupId);

      final created = await store.createGroup(' Ski Trip ');
      await _settle();
      final createdEntry = service.activityOf(created).single;
      expect(createdEntry.type, GroupActivityType.created);
      expect(createdEntry.detail, 'Ski Trip');

      await store.joinWithCode('TRP-7M2Q');
      await _settle();
      final joined = service.activityOf('cappadocia-crew').first;
      expect(joined.type, GroupActivityType.joined);
      expect(joined.actorId, 'ada');
    });

    test('a failed feed write does not undo the action', () async {
      await bound();
      service.activityError = const DataServiceException('offline');
      expect(
        await store.inviteByUsername(groupId, 'demoelif'),
        InviteResult.added,
      );
      await _settle();
      expect(store.byId(groupId)!.memberIds, contains('demo-elif'));
      expect(
        service.activityOf(groupId).map((entry) => entry.type),
        isNot(contains(GroupActivityType.memberAdded)),
      );
    });

    test('a load error is shown and retry loads the feed', () async {
      await bound();
      service.error = const DataServiceException('offline');
      store.watchActivity(groupId);
      await _settle();
      expect(store.activityError(groupId), 'offline');
      expect(store.isActivityLoading(groupId), isFalse);

      service.error = null;
      store.retryActivity(groupId);
      await _settle();
      expect(store.activityError(groupId), isNull);
      expect(store.activityOf(groupId), isNotEmpty);
      store.stopWatchingActivity(groupId);
    });

    test('the feed stays live until the last watcher stops', () async {
      await bound();
      store
        ..watchActivity(groupId)
        ..watchActivity(groupId);
      await _settle();
      store.stopWatchingActivity(groupId);
      expect(store.activityOf(groupId), isNotEmpty);

      store.stopWatchingActivity(groupId);
      expect(store.activityOf(groupId), isEmpty);

      store.watchActivity(groupId);
      await _settle();
      store.clear();
      expect(store.activityOf(groupId), isEmpty);
    });

    test('names of everyone in the feed are loaded', () async {
      final users = UserStore(FakeUserService.seeded());
      await bound(userStore: users);
      store.watchActivity(groupId);
      await _settle();
      await _settle();
      expect(users.firstNameOf('naz'), 'Naz');
      store.stopWatchingActivity(groupId);
    });
  });

  group('owner tools', () {
    const groupId = 'interrail-gang';

    test('the owner renames a group and sets its look', () async {
      await bound();
      expect(store.isOwnerOf(groupId), isTrue);
      expect(
        await store.updateGroupDetails(
          groupId,
          name: ' Interrail 2027 ',
          emoji: '🚆',
          colorIndex: 3,
        ),
        isTrue,
      );
      final group = store.byId(groupId)!;
      expect(group.name, 'Interrail 2027');
      expect(group.emoji, '🚆');
      expect(group.colorIndex, 3);
      await _settle();
      final latest = service.activityOf(groupId).first;
      expect(latest.type, GroupActivityType.renamed);
      expect(latest.detail, 'Interrail 2027');

      // Clearing the look is a change; the same values again are not.
      expect(
        await store.updateGroupDetails(groupId, name: 'Interrail 2027'),
        isTrue,
      );
      expect(store.byId(groupId)!.emoji, isNull);
      expect(store.byId(groupId)!.colorIndex, isNull);
      expect(
        await store.updateGroupDetails(groupId, name: 'Interrail 2027'),
        isFalse,
      );
      // Only the look changed, so no new rename entry was added.
      await _settle();
      expect(
        service
            .activityOf(groupId)
            .where((e) => e.type == GroupActivityType.renamed),
        hasLength(1),
      );
    });

    test('details are checked before anything is written', () async {
      await bound();
      final writes = service.writeCount;
      await expectLater(
        store.updateGroupDetails(groupId, name: '  '),
        throwsArgumentError,
      );
      await expectLater(
        store.updateGroupDetails(groupId, name: 'X', colorIndex: 8),
        throwsRangeError,
      );
      await expectLater(
        store.createGroup('Ski', colorIndex: -1),
        throwsRangeError,
      );
      expect(service.writeCount, writes);

      final id = await store.createGroup('Ski', emoji: ' 🏔️ ', colorIndex: 0);
      expect(store.byId(id)!.emoji, '🏔️');
      expect(store.byId(id)!.colorIndex, 0);
    });

    test('ownership moves to a current member only', () async {
      await bound();
      expect(await store.transferOwnership(groupId, 'ada'), isFalse);
      expect(await store.transferOwnership(groupId, 'nobody'), isFalse);

      expect(await store.transferOwnership(groupId, 'naz'), isTrue);
      expect(store.byId(groupId)!.ownerId, 'naz');
      expect(store.isOwnerOf(groupId), isFalse);
      await _settle();
      final latest = service.activityOf(groupId).first;
      expect(latest.type, GroupActivityType.ownerChanged);
      expect(latest.targetUserId, 'naz');

      // Ada is no longer the owner: she can be removed but cannot act.
      expect(await store.transferOwnership(groupId, 'ata'), isFalse);
      expect(
        await store.updateGroupDetails(groupId, name: 'Mine now'),
        isFalse,
      );
      expect(await store.deleteGroup(groupId), isFalse);
      expect(service.groups[groupId]!.name, 'Interrail Gang');
    });

    test('a member who left cannot become the owner', () async {
      await bound();
      final id = await store.createGroup('Ski');
      final code = store.byId(id)!.inviteCode;
      await service.joinGroupWithCode(code, 'naz');
      await service.leaveGroup(id, 'naz');
      await _settle();
      expect(await store.transferOwnership(id, 'naz'), isFalse);
    });

    test('the owner deletes a group with its code and feed', () async {
      await bound();
      store.watchActivity(groupId);
      await _settle();
      expect(await store.deleteGroup(groupId), isTrue);
      expect(store.byId(groupId), isNull);
      expect(store.activityOf(groupId), isEmpty);
      expect(service.groups.containsKey(groupId), isFalse);
      expect(service.inviteCodes.containsKey('TRP-4K9X'), isFalse);
      expect(service.activityOf(groupId), isEmpty);
      expect(await store.joinWithCode('TRP-4K9X'), (JoinResult.notFound, null));
      store.stopWatchingActivity(groupId);
    });

    test('failed owner actions reach the caller', () async {
      await bound();
      service.error = const DataServiceException('offline');
      await expectLater(
        store.updateGroupDetails(groupId, name: 'New'),
        throwsA(isA<DataServiceException>()),
      );
      await expectLater(
        store.transferOwnership(groupId, 'naz'),
        throwsA(isA<DataServiceException>()),
      );
      await expectLater(
        store.deleteGroup(groupId),
        throwsA(isA<DataServiceException>()),
      );
      service.error = null;
      expect(store.byId(groupId)!.name, 'Interrail Gang');
      expect(store.byId(groupId)!.ownerId, 'ada');
    });
  });
}
