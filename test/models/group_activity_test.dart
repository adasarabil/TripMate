import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripmate/models/group_activity.dart';

void main() {
  final createdAt = DateTime.utc(2026, 12, 14, 18, 30);

  test('round-trips through a map', () {
    final entry = GroupActivity(
      id: 'a1',
      groupId: 'interrail-gang',
      type: GroupActivityType.memberAdded,
      actorId: 'ada',
      targetUserId: 'demo-elif',
      createdAt: createdAt,
    );
    final map = entry.toMap();
    expect(map['type'], 'memberAdded');
    expect(map.containsKey('detail'), isFalse);

    final parsed = GroupActivity.tryFromMap(map)!;
    expect(parsed.id, 'a1');
    expect(parsed.groupId, 'interrail-gang');
    expect(parsed.type, GroupActivityType.memberAdded);
    expect(parsed.actorId, 'ada');
    expect(parsed.targetUserId, 'demo-elif');
    expect(parsed.detail, isNull);
    expect(parsed.createdAt.isAtSameMomentAs(createdAt), isTrue);
  });

  test('reads Firestore timestamps and uses the document IDs', () {
    final parsed = GroupActivity.tryFromMap(
      {
        'type': 'created',
        'actorId': 'ada',
        'detail': 'Ski Trip',
        'createdAt': Timestamp.fromDate(createdAt),
      },
      id: 'doc-1',
      groupId: 'group-1',
    )!;
    expect(parsed.id, 'doc-1');
    expect(parsed.groupId, 'group-1');
    expect(parsed.detail, 'Ski Trip');
    expect(parsed.targetUserId, isNull);
    expect(parsed.createdAt.isAtSameMomentAs(createdAt), isTrue);
  });

  test('unknown or missing types are skipped, other gaps do not throw', () {
    expect(GroupActivity.tryFromMap({'type': 'pollCreated'}), isNull);
    expect(GroupActivity.tryFromMap({}), isNull);

    final sparse = GroupActivity.tryFromMap({'type': 'left', 'actorId': 42})!;
    expect(sparse.actorId, isEmpty);
    expect(sparse.groupId, isEmpty);
  });
}
