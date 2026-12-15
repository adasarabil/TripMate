import 'package:flutter_test/flutter_test.dart';
import 'package:tripmate/features/groups/group_activity_view.dart';
import 'package:tripmate/models/group_activity.dart';

void main() {
  GroupActivity entry(
    GroupActivityType type, {
    String actorId = 'naz',
    String? targetUserId,
  }) => GroupActivity(
    id: 'a',
    groupId: 'g',
    type: type,
    actorId: actorId,
    targetUserId: targetUserId,
    createdAt: DateTime(2026, 12, 14),
  );

  String describe(GroupActivity e) => describeGroupActivity(
    e,
    nameOf: (uid) => {'naz': 'Naz', 'ata': 'Ata'}[uid] ?? 'Former member',
    currentUserId: 'ada',
  );

  test('sentences name the actor and target, and say you for yourself', () {
    expect(describe(entry(GroupActivityType.joined)), 'Naz joined the group');
    expect(describe(entry(GroupActivityType.left)), 'Naz left the group');
    expect(
      describe(entry(GroupActivityType.created, actorId: 'ada')),
      'You created the group',
    );
    expect(
      describe(entry(GroupActivityType.memberAdded, targetUserId: 'ada')),
      'Naz added you',
    );
    expect(
      describe(
        entry(
          GroupActivityType.memberRemoved,
          actorId: 'ada',
          targetUserId: 'gone',
        ),
      ),
      'You removed Former member',
    );
    expect(
      describe(entry(GroupActivityType.memberAdded, actorId: '')),
      'Someone added someone',
    );
  });

  test('renames quote the new name and owner changes name the member', () {
    final renamed = GroupActivity(
      id: 'r',
      groupId: 'g',
      type: GroupActivityType.renamed,
      actorId: 'naz',
      detail: 'Balkan 2027',
      createdAt: DateTime(2026, 12, 14),
    );
    expect(describe(renamed), 'Naz renamed the group to “Balkan 2027”');
    expect(describe(entry(GroupActivityType.renamed)), 'Naz renamed the group');
    expect(
      describe(
        entry(
          GroupActivityType.ownerChanged,
          actorId: 'ada',
          targetUserId: 'ata',
        ),
      ),
      'You made Ata the owner',
    );
  });

  test('relative time goes from just now to a date', () {
    final now = DateTime(2026, 12, 14, 18);
    String ago(Duration d) => relativeTime(now.subtract(d), now: now);

    expect(ago(const Duration(seconds: 30)), 'just now');
    expect(ago(const Duration(minutes: 5)), '5 min ago');
    expect(ago(const Duration(hours: 3)), '3 h ago');
    expect(ago(const Duration(days: 2)), '2 d ago');
    expect(ago(const Duration(days: 10)), '4 Dec');
    expect(relativeTime(DateTime(2025, 7, 14), now: now), '14 Jul 2025');
  });
}
