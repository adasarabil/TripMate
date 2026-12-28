import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../data/demo_seed_data.dart';
import '../models/models.dart';
import 'firestore_offline.dart';
import 'service_exception.dart';

/// Seeds shared catalog records and optional one-time demo workspaces in
/// Cloud Firestore.
abstract interface class SeedService {
  /// Populates `nearby_places` from [DemoSeedData.nearbyPlaces] if empty.
  Future<void> ensureCatalogSeeded();

  /// Populates a one-time demo workspace for [demoUser] when that user does
  /// not yet belong to any group.
  Future<void> seedDemoWorkspaceForUser(AppUser demoUser);
}

/// Prepared documents for a one-time demo workspace bound to a specific user.
@immutable
class DemoWorkspaceSeed {
  const DemoWorkspaceSeed({
    required this.users,
    required this.groups,
    required this.inviteCodes,
    required this.trips,
    required this.transportOptions,
    required this.activities,
    required this.placeLogs,
    required this.expenses,
  });

  final List<AppUser> users;
  final List<Group> groups;
  final Map<String, Map<String, String>> inviteCodes;
  final List<Trip> trips;
  final List<TransportOption> transportOptions;
  final List<Activity> activities;
  final List<PlaceLog> placeLogs;
  final List<Expense> expenses;
}

typedef _BatchWrite = ({
  DocumentReference<Map<String, dynamic>> reference,
  Map<String, dynamic> data,
});

/// [SeedService] backed by Cloud Firestore.
class FirestoreSeedService implements SeedService {
  FirestoreSeedService({this._firestore});

  static const String _seedOwnerId = 'ada';
  static const int _maxBatchOperations = 450;

  final FirebaseFirestore? _firestore;

  FirebaseFirestore get _db => _firestore ?? FirebaseFirestore.instance;

  /// Builds typed workspace models from [DemoSeedData], remapping all
  /// `'ada'` user references to [demoUser.id] while preserving demo
  /// co-traveler profiles.
  static DemoWorkspaceSeed buildDemoWorkspace(AppUser demoUser) {
    final targetUid = demoUser.id.trim();
    if (targetUid.isEmpty) {
      throw const DataServiceException(
        'Demo user ID cannot be empty.',
        code: 'invalid-argument',
      );
    }

    String remapId(String rawId) => rawId == _seedOwnerId ? targetUid : rawId;

    List<String> remapIds(List<String> rawIds) {
      final result = <String>[];
      final seen = <String>{};
      for (final rawId in rawIds) {
        final mapped = remapId(rawId);
        if (mapped.isNotEmpty && seen.add(mapped)) {
          result.add(mapped);
        }
      }
      return List.unmodifiable(result);
    }

    final defaultCreatedAt = parseOptionalDateTime(
      DemoSeedData.demoUsers.first['createdAt'],
    );
    final normalizedDemoUser = demoUser.copyWith(
      id: targetUid,
      createdAt: demoUser.createdAt ?? defaultCreatedAt,
    );

    final users = <AppUser>[normalizedDemoUser];
    for (final raw in DemoSeedData.demoUsers) {
      final parsed = AppUser.fromJson(raw);
      if (parsed.id == _seedOwnerId || parsed.id == targetUid) continue;
      users.add(parsed);
    }

    final groups = <Group>[];
    final inviteCodes = <String, Map<String, String>>{};
    for (final raw in DemoSeedData.groups) {
      final parsed = Group.fromJson(raw);
      final mappedGroup = parsed.copyWith(
        ownerId: remapId(parsed.ownerId),
        memberIds: remapIds(parsed.memberIds),
        hiddenByUserIds: remapIds(parsed.hiddenByUserIds),
      );
      groups.add(mappedGroup);
      final normalizedCode = Group.normalizeInviteCode(mappedGroup.inviteCode);
      if (normalizedCode.isNotEmpty) {
        inviteCodes[normalizedCode] = {
          'groupId': mappedGroup.id,
          'ownerId': mappedGroup.ownerId,
        };
      }
    }

    final trips = <Trip>[
      for (final raw in DemoSeedData.trips)
        () {
          final parsed = Trip.fromJson(raw);
          return parsed.copyWith(
            ownerId: remapId(parsed.ownerId),
            memberIds: remapIds(parsed.memberIds),
          );
        }(),
    ];

    final transportOptions = <TransportOption>[
      for (final raw in DemoSeedData.transportOptions)
        TransportOption.fromJson(raw),
    ];

    final activities = <Activity>[
      for (final raw in DemoSeedData.activities) Activity.fromJson(raw),
    ];

    final placeLogs = <PlaceLog>[
      for (final raw in DemoSeedData.placeLogs)
        () {
          final parsed = PlaceLog.fromJson(raw);
          return parsed.copyWith(authorId: remapId(parsed.authorId));
        }(),
    ];

    final expenses = <Expense>[
      for (final raw in DemoSeedData.expenses)
        () {
          final parsed = Expense.fromJson(raw);
          final remappedShares = <String, int>{};
          for (final entry in parsed.sharesMinorById.entries) {
            final memberId = remapId(entry.key);
            remappedShares.update(
              memberId,
              (existing) => existing + entry.value,
              ifAbsent: () => entry.value,
            );
          }
          return parsed.copyWith(
            paidByUserId: remapId(parsed.paidByUserId),
            sharesMinorById: remappedShares,
          );
        }(),
    ];

    return DemoWorkspaceSeed(
      users: List.unmodifiable(users),
      groups: List.unmodifiable(groups),
      inviteCodes: Map.unmodifiable(inviteCodes),
      trips: List.unmodifiable(trips),
      transportOptions: List.unmodifiable(transportOptions),
      activities: List.unmodifiable(activities),
      placeLogs: List.unmodifiable(placeLogs),
      expenses: List.unmodifiable(expenses),
    );
  }

  @override
  Future<void> ensureCatalogSeeded() async {
    try {
      final collection = _db.collection('nearby_places');
      final existing = await collection.limit(1).get();
      if (existing.docs.isNotEmpty) return;

      final writes = <_BatchWrite>[
        for (final raw in DemoSeedData.nearbyPlaces)
          () {
            final place = NearbyPlace.fromJson(raw);
            return (reference: collection.doc(place.id), data: place.toMap());
          }(),
      ];

      await _commitWrites(writes);
    } catch (error) {
      throw mapFirestoreException(
        error,
        fallback: 'Could not seed nearby places catalog.',
      );
    }
  }

  @override
  Future<void> seedDemoWorkspaceForUser(AppUser demoUser) async {
    final workspace = buildDemoWorkspace(demoUser);
    final targetUid = workspace.users.first.id;

    try {
      final existingGroups = await _db
          .collection('groups')
          .where('memberIds', arrayContains: targetUid)
          .limit(1)
          .get();
      if (existingGroups.docs.isNotEmpty) return;

      final usersCollection = _db.collection('users');
      final groupsCollection = _db.collection('groups');
      final inviteCodesCollection = _db.collection('invite_codes');
      final tripsCollection = _db.collection('trips');

      final writes = <_BatchWrite>[
        for (final user in workspace.users)
          (reference: usersCollection.doc(user.id), data: user.toMap()),
        for (final group in workspace.groups)
          (reference: groupsCollection.doc(group.id), data: group.toMap()),
        for (final entry in workspace.inviteCodes.entries)
          (reference: inviteCodesCollection.doc(entry.key), data: entry.value),
        for (final trip in workspace.trips)
          (reference: tripsCollection.doc(trip.id), data: trip.toMap()),
        for (final option in workspace.transportOptions)
          (
            reference: tripsCollection
                .doc(option.tripId)
                .collection('transport_options')
                .doc(option.id),
            data: option.toMap(),
          ),
        for (final activity in workspace.activities)
          (
            reference: tripsCollection
                .doc(activity.tripId)
                .collection('activities')
                .doc(activity.id),
            data: activity.toMap(),
          ),
        for (final log in workspace.placeLogs)
          (
            reference: tripsCollection
                .doc(log.tripId)
                .collection('place_logs')
                .doc(log.id),
            data: log.toMap(),
          ),
        for (final expense in workspace.expenses)
          (
            reference: tripsCollection
                .doc(expense.tripId)
                .collection('expenses')
                .doc(expense.id),
            data: expense.toMap(),
          ),
      ];

      await _commitWrites(writes);
    } catch (error) {
      throw mapFirestoreException(
        error,
        fallback: 'Could not seed demo workspace.',
      );
    }
  }

  Future<void> _commitWrites(List<_BatchWrite> writes) async {
    for (var i = 0; i < writes.length; i += _maxBatchOperations) {
      final end = i + _maxBatchOperations > writes.length
          ? writes.length
          : i + _maxBatchOperations;
      final batch = _db.batch();
      for (var j = i; j < end; j++) {
        final write = writes[j];
        batch.set(write.reference, write.data);
      }
      await sendOrQueue(batch.commit());
    }
  }
}
