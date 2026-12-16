import 'package:flutter_test/flutter_test.dart';
import 'package:tripmate/data/demo_seed_data.dart';
import 'package:tripmate/models/checklist_item.dart';

void main() {
  test('round-trips through a map', () {
    final item = ChecklistItem(
      id: 'item-1',
      tripId: 'interrail-summer',
      title: 'Passport',
      createdBy: 'ada',
      assigneeId: 'ata',
      done: true,
      createdAt: DateTime.utc(2026, 12, 1, 10).toLocal(),
    );
    expect(ChecklistItem.fromMap(item.toMap()), item);
    expect(item.toMap()['createdAt'], '2026-12-01T10:00:00.000Z');
  });

  test('missing or broken fields fall back safely', () {
    final item = ChecklistItem.fromMap({
      'title': 'Adapter',
      'done': 'yes please',
      'assigneeId': '',
    }, id: 'doc-id');
    expect(item.id, 'doc-id');
    expect(item.tripId, '');
    expect(item.done, isFalse);
    expect(item.assigneeId, isNull);
    expect(item.isForEveryone, isTrue);
    expect(item.createdAt, isNull);
  });

  test('copyWith can clear the assignee', () {
    const item = ChecklistItem(
      id: 'a',
      tripId: 't',
      title: 'Padlock',
      createdBy: 'ata',
      assigneeId: 'arda',
    );
    expect(item.copyWith(done: true).assigneeId, 'arda');
    expect(item.copyWith(clearAssignee: true).assigneeId, isNull);
  });

  test('sample checklist belongs to the Interrail trip and its members', () {
    final trip = DemoSeedData.trips.firstWhere(
      (t) => t['id'] == 'interrail-summer',
    );
    final members = List<String>.from(trip['memberIds'] as List);
    final items = DemoSeedData.checklistItems.map(ChecklistItem.fromJson);
    expect(items, isNotEmpty);
    for (final item in items) {
      expect(item.tripId, 'interrail-summer');
      expect(item.title, isNotEmpty);
      expect(members, contains(item.createdBy));
      if (item.assigneeId case final id?) expect(members, contains(id));
    }
    expect(items.map((i) => i.id).toSet(), hasLength(items.length));
  });
}
