import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/demo_seed_data.dart';
import '../models/checklist_item.dart';
import 'checklist_service.dart';

/// [ChecklistService] that keeps checklist items in memory.
///
/// Used when Firebase is not initialized, so the app runs without it; tests
/// use the `FakeChecklistService` subclass. Changes are sent to listeners
/// right away; the first list of a new listener arrives in a microtask, so a
/// screen can start listening while it builds.
class InMemoryChecklistService implements ChecklistService {
  InMemoryChecklistService({List<ChecklistItem> items = const []})
    : _items = List.of(items);

  /// Starts with the sample Interrail checklist from [DemoSeedData].
  InMemoryChecklistService.seeded()
    : this(
        items: DemoSeedData.checklistItems.map(ChecklistItem.fromJson).toList(),
      );

  final List<ChecklistItem> _items;
  final _changes = StreamController<void>.broadcast(sync: true);
  var _sequence = 0;

  /// Items of [tripId] as stored, in the order they were added.
  List<ChecklistItem> itemsOf(String tripId) =>
      List.unmodifiable(_items.where((item) => item.tripId == tripId));

  @override
  Stream<List<ChecklistItem>> watchItems(String tripId) {
    return Stream.multi((controller) {
      var cancelled = false;
      scheduleMicrotask(() {
        if (!cancelled) controller.addSync(itemsOf(tripId));
      });
      final subscription = _changes.stream.listen(
        (_) => controller.addSync(itemsOf(tripId)),
      );
      controller.onCancel = () {
        cancelled = true;
        return subscription.cancel();
      };
    });
  }

  @override
  Future<String> addItem(ChecklistItem item) async {
    beforeWrite();
    String id;
    do {
      id = 'item-${++_sequence}';
    } while (_items.any((i) => i.id == id));
    _items.add(item.copyWith(id: id));
    _emit();
    return id;
  }

  @override
  Future<void> updateItem(ChecklistItem item) async {
    beforeWrite();
    final index = _indexOf(item.tripId, item.id);
    if (index == -1) return;
    _items[index] = item;
    _emit();
  }

  @override
  Future<void> setDone(String tripId, String itemId, bool done) async {
    beforeWrite();
    final index = _indexOf(tripId, itemId);
    if (index == -1) return;
    _items[index] = _items[index].copyWith(done: done);
    _emit();
  }

  @override
  Future<void> deleteItem(String tripId, String itemId) async {
    beforeWrite();
    _items.removeWhere((i) => i.tripId == tripId && i.id == itemId);
    _emit();
  }

  /// Called before every write; test subclasses override it to fail on purpose.
  @protected
  void beforeWrite() {}

  /// Closes the change stream; call from `tearDown` when needed.
  Future<void> dispose() => _changes.close();

  int _indexOf(String tripId, String itemId) =>
      _items.indexWhere((i) => i.tripId == tripId && i.id == itemId);

  void _emit() {
    if (!_changes.isClosed) _changes.add(null);
  }
}
