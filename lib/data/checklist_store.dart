import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/checklist_item.dart';
import '../services/checklist_service.dart';
import '../services/service_exception.dart';

export '../models/checklist_item.dart';

/// The shared checklist of one trip, kept in sync with a [ChecklistService].
///
/// [bindTrip] starts listening; calling it again for the same trip does
/// nothing, and it must be called from `initState` or a post-frame callback,
/// never from `build`. Writes update the local list right away
/// (write-through), and the live listener then keeps every screen in sync.
class ChecklistStore extends ChangeNotifier {
  ChecklistStore({required this._service});

  final ChecklistService _service;

  String? _tripId;
  List<ChecklistItem>? _items;
  String? _error;
  StreamSubscription<List<ChecklistItem>>? _subscription;
  var _disposed = false;

  // Binding

  /// Listens to the checklist of [tripId], and stops listening to the
  /// previous trip.
  void bindTrip(String tripId) {
    if (_tripId == tripId) return;
    _subscription?.cancel();
    _tripId = tripId;
    _items = null;
    _error = null;
    _subscription = _service
        .watchItems(tripId)
        .listen(
          (items) {
            _items = _sorted(items);
            _error = null;
            _notify();
          },
          onError: (Object error) {
            _error = error is DataServiceException
                ? error.message
                : 'Could not load the checklist.';
            _notify();
          },
        );
  }

  /// Listens to the trip again after a loading error.
  void retry() {
    final tripId = _tripId;
    if (tripId == null) return;
    _tripId = null;
    bindTrip(tripId);
    _notify();
  }

  // State

  /// True until the first list has arrived.
  bool get isLoading => _items == null && _error == null;

  /// Message to show when the checklist could not be loaded.
  String? get errorMessage => _error;

  /// Open items first, then ticked ones; each group oldest first.
  List<ChecklistItem> get items =>
      List.unmodifiable(_items ?? const <ChecklistItem>[]);

  /// Items for [userId] or for everyone.
  List<ChecklistItem> itemsFor(String userId) => [
    for (final item in items)
      if (item.isForEveryone || item.assigneeId == userId) item,
  ];

  int get doneCount => items.where((item) => item.done).length;

  ChecklistItem? byId(String id) {
    for (final item in items) {
      if (item.id == id) return item;
    }
    return null;
  }

  // Writes

  /// Saves a new item and returns its ID. Throws [ArgumentError] for an
  /// empty title and a [DataServiceException] when it could not be saved.
  Future<String> addItem({
    required String tripId,
    required String title,
    required String createdBy,
    String? assigneeId,
  }) async {
    final draft = ChecklistItem(
      id: '',
      tripId: tripId,
      title: _validTitle(title),
      createdBy: createdBy,
      assigneeId: assigneeId,
      createdAt: DateTime.now().toUtc(),
    );
    final id = await _service.addItem(draft);
    _put(draft.copyWith(id: id));
    return id;
  }

  /// Saves the new title and assignee of [item].
  Future<void> updateItem(
    ChecklistItem item, {
    required String title,
    String? assigneeId,
  }) async {
    final saved = item.copyWith(
      title: _validTitle(title),
      assigneeId: assigneeId,
      clearAssignee: assigneeId == null,
    );
    await _service.updateItem(saved);
    _put(saved);
  }

  /// Ticks or unticks [item].
  Future<void> setDone(ChecklistItem item, bool done) async {
    if (item.done == done) return;
    await _service.setDone(item.tripId, item.id, done);
    _put(item.copyWith(done: done));
  }

  /// Removes the item with [id]. Returns false when it is not in the list.
  Future<bool> removeItem(String id) async {
    final item = byId(id);
    if (item == null) return false;
    await _service.deleteItem(item.tripId, id);
    _items = [
      for (final i in _items ?? const <ChecklistItem>[])
        if (i.id != id) i,
    ];
    _notify();
    return true;
  }

  // Helpers

  static String _validTitle(String title) {
    final text = title.trim();
    if (text.isEmpty) throw ArgumentError.value(title, 'title', 'is empty');
    if (text.length > 120) {
      throw ArgumentError.value(title, 'title', 'is longer than 120');
    }
    return text;
  }

  void _put(ChecklistItem item) {
    if (item.tripId != _tripId) return;
    final list = List.of(_items ?? const <ChecklistItem>[]);
    final index = list.indexWhere((i) => i.id == item.id);
    if (index == -1) {
      list.add(item);
    } else {
      list[index] = item;
    }
    _items = _sorted(list);
    _notify();
  }

  static List<ChecklistItem> _sorted(List<ChecklistItem> items) {
    final indexed = [for (var i = 0; i < items.length; i++) (i, items[i])];
    indexed.sort((a, b) {
      if (a.$2.done != b.$2.done) return a.$2.done ? 1 : -1;
      final timeA = a.$2.createdAt;
      final timeB = b.$2.createdAt;
      if (timeA != null && timeB != null) {
        final byTime = timeA.compareTo(timeB);
        if (byTime != 0) return byTime;
      } else if (timeA != null || timeB != null) {
        return timeA == null ? 1 : -1;
      }
      return a.$1.compareTo(b.$1);
    });
    return [for (final entry in indexed) entry.$2];
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _subscription?.cancel();
    super.dispose();
  }
}
