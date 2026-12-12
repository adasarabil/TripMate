import 'package:flutter_test/flutter_test.dart';
import 'package:tripmate/models/group.dart';

import '../helpers/fake_group_service.dart';

void main() {
  late FakeGroupService service;

  setUp(() => service = FakeGroupService.seeded());
  tearDown(() => service.dispose());

  test('seeded data resolves invite codes to groups', () async {
    expect(service.groups, hasLength(4));
    expect(
      await service.resolveGroupIdByInviteCode('TRP-4K9X'),
      'interrail-gang',
    );
    expect(await service.resolveGroupIdByInviteCode('TRP-NONE'), isNull);
    expect((await service.getGroup('cappadocia-crew'))!.ownerId, 'naz');
  });

  test('a user only sees groups they are a member of', () async {
    final groups = await service.watchGroupsForUser('arda').first;
    expect(groups.map((g) => g.id), ['interrail-gang', 'balkan-tour']);
  });

  test('createGroup writes the group and a new unique invite code', () async {
    final id = await service.createGroup(name: 'Ski Trip', ownerId: 'arda');
    final group = (await service.getGroup(id))!;

    expect(group.name, 'Ski Trip');
    expect(group.memberIds, ['arda']);
    expect(group.tripIds, isEmpty);
    expect(group.createdAt, isNotNull);
    expect(await service.resolveGroupIdByInviteCode(group.inviteCode), id);

    final second = await service.createGroup(name: 'B', ownerId: 'arda');
    expect(
      (await service.getGroup(second))!.inviteCode,
      isNot(group.inviteCode),
    );
  });

  test('joining by code adds the user to the group and its trips', () async {
    final joined = await service.joinGroupWithCode('TRP-IZ3R', 'arda');

    expect(joined!.memberIds, contains('arda'));
    expect(service.tripMemberIds['weekend-in-izmir'], contains('arda'));
    expect(await service.joinGroupWithCode('TRP-NONE', 'arda'), isNull);
  });

  test('leaving hides the group; joining again shows it', () async {
    await service.leaveGroup('balkan-tour', 'arda');
    var group = (await service.getGroup('balkan-tour'))!;
    expect(group.memberIds, contains('arda'));
    expect(group.isVisibleTo('arda'), isFalse);

    group = (await service.joinGroupWithCode('TRP-BL4N', 'arda'))!;
    expect(group.isVisibleTo('arda'), isTrue);
    expect(group.memberIds.where((id) => id == 'arda'), hasLength(1));
  });

  test('add and remove member keep trip members in sync', () async {
    await service.addMember('interrail-gang', 'demo-elif');
    expect(service.tripMemberIds['interrail-summer'], contains('demo-elif'));

    await service.removeMember('interrail-gang', 'demo-elif');
    final group = (await service.getGroup('interrail-gang'))!;
    expect(group.memberIds, isNot(contains('demo-elif')));
    expect(
      service.tripMemberIds['interrail-summer'],
      isNot(contains('demo-elif')),
    );
  });

  test('deleteGroup removes the group and its invite code', () async {
    await service.deleteGroup('cappadocia-crew');
    expect(await service.getGroup('cappadocia-crew'), isNull);
    expect(await service.resolveGroupIdByInviteCode('TRP-7M2Q'), isNull);
  });

  test('watchers receive every change', () async {
    final updates = <List<Group>>[];
    final sub = service.watchGroupsForUser('arda').listen(updates.add);
    await pumpEventQueue();

    await service.createGroup(name: 'New', ownerId: 'arda');
    await pumpEventQueue();
    await sub.cancel();

    expect(updates.map((list) => list.length), [2, 3]);
  });

  test('a set error makes calls fail', () async {
    service.error = StateError('offline');
    await expectLater(service.getGroup('balkan-tour'), throwsStateError);
    await expectLater(
      service.createGroup(name: 'X', ownerId: 'arda'),
      throwsStateError,
    );
    await expectLater(
      service.watchGroupsForUser('arda').first,
      throwsStateError,
    );
    expect(service.groups, hasLength(4));
  });
}
