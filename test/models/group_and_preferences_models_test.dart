import 'package:cloud_firestore/cloud_firestore.dart' show Timestamp;
import 'package:flutter_test/flutter_test.dart';
import 'package:tripmate/data/group_store.dart' as store;
import 'package:tripmate/models/group.dart';
import 'package:tripmate/models/user_preferences.dart';

void main() {
  group('Group', () {
    final created = DateTime.utc(2026, 12, 1, 10);
    final full = <String, dynamic>{
      'id': 'interrail-gang',
      'name': 'Interrail Gang',
      'inviteCode': 'TRP-4K9X',
      'ownerId': 'uid_ada',
      'memberIds': ['uid_ada', 'uid_naz', 'uid_arda'],
      'hiddenByUserIds': ['uid_arda'],
      'tripIds': ['interrail-summer'],
      'createdAt': '2026-12-01T10:00:00.000Z',
    };

    test('reads every field from a full map', () {
      final group = Group.fromMap(full);
      expect(group.id, 'interrail-gang');
      expect(group.name, 'Interrail Gang');
      expect(group.inviteCode, 'TRP-4K9X');
      expect(group.ownerId, 'uid_ada');
      expect(group.memberIds, ['uid_ada', 'uid_naz', 'uid_arda']);
      expect(group.hiddenByUserIds, ['uid_arda']);
      expect(group.tripIds, ['interrail-summer']);
      expect(group.createdAt, created.toLocal());
    });

    test('an empty map does not throw and uses safe defaults', () {
      final group = Group.fromMap(const {});
      expect(group.id, '');
      expect(group.name, 'Untitled group');
      expect(group.inviteCode, '');
      expect(group.ownerId, '');
      expect(group.memberIds, isEmpty);
      expect(group.hiddenByUserIds, isEmpty);
      expect(group.tripIds, isEmpty);
      expect(group.createdAt, isNull);
    });

    test('null, wrong-typed and mixed fields are skipped', () {
      final group = Group.fromMap({
        'name': 42,
        'inviteCode': null,
        'ownerId': ['uid_ada'],
        'memberIds': ['uid_ada', 7, null, '  ', ' uid_naz '],
        'hiddenByUserIds': 'uid_ada',
        'tripIds': {'a': 1},
        'createdAt': 'not a date',
      });
      expect(group.name, 'Untitled group');
      expect(group.inviteCode, '');
      expect(group.ownerId, '');
      expect(group.memberIds, ['uid_ada', 'uid_naz']);
      expect(group.hiddenByUserIds, isEmpty);
      expect(group.tripIds, isEmpty);
      expect(group.createdAt, isNull);
    });

    test('document ID wins over the map ID and invite code is normalized', () {
      final group = Group.fromMap({
        ...full,
        'inviteCode': '  trp-7m2q ',
      }, id: 'doc-id');
      expect(group.id, 'doc-id');
      expect(group.inviteCode, 'TRP-7M2Q');
      expect(Group.fromMap(full, id: '  ').id, 'interrail-gang');
    });

    test('reads Firestore Timestamp and epoch createdAt values', () {
      final fromTimestamp = Group.fromMap({
        'createdAt': Timestamp.fromDate(created),
      });
      final fromEpoch = Group.fromMap({
        'createdAt': created.millisecondsSinceEpoch,
      });
      expect(fromTimestamp.createdAt, created.toLocal());
      expect(fromEpoch.createdAt, created.toLocal());
    });

    test('lists from a map cannot be changed afterwards', () {
      final group = Group.fromMap(full);
      expect(() => group.memberIds.add('x'), throwsUnsupportedError);
      expect(() => group.tripIds.add('x'), throwsUnsupportedError);
    });

    test('isVisibleTo needs membership and not having left', () {
      final group = Group.fromMap(full);
      expect(group.isVisibleTo('uid_naz'), isTrue);
      expect(group.isVisibleTo('uid_arda'), isFalse);
      expect(group.isVisibleTo('uid_stranger'), isFalse);
    });

    test('toMap and fromMap round-trip, including JSON names', () {
      final group = Group.fromMap(full);
      expect(group.toMap(), full);
      expect(Group.fromMap(group.toMap()), group);
      expect(Group.fromJson(group.toJson()), group);
      expect(Group.fromMap(group.toMap()).hashCode, group.hashCode);
    });

    test('emoji and color are optional and only written when set', () {
      final plain = Group.fromMap(full);
      expect(plain.emoji, isNull);
      expect(plain.colorIndex, isNull);
      expect(plain.toMap().containsKey('emoji'), isFalse);
      expect(plain.toMap().containsKey('colorIndex'), isFalse);

      final styled = Group.fromMap({...full, 'emoji': '🚆', 'colorIndex': 2});
      expect(styled.emoji, '🚆');
      expect(styled.colorIndex, 2);
      expect(Group.fromMap(styled.toMap()), styled);
      expect(styled, isNot(plain));

      final cleared = styled.copyWith(clearEmoji: true, clearColorIndex: true);
      expect(cleared, plain);
    });

    test('blank emoji and out-of-range colors are ignored', () {
      for (final color in [-1, Group.colorCount, 'blue', 2.5]) {
        expect(
          Group.fromMap({...full, 'colorIndex': color}).colorIndex,
          isNull,
          reason: '$color',
        );
      }
      expect(Group.fromMap({...full, 'colorIndex': '4'}).colorIndex, 4);
      expect(Group.fromMap({...full, 'emoji': '  '}).emoji, isNull);
    });

    test('a group without createdAt writes null', () {
      final group = Group.fromMap({...full}..remove('createdAt'));
      expect(group.toMap()['createdAt'], isNull);
      expect(Group.fromMap(group.toMap()), group);
    });

    test('copyWith replaces only the given fields', () {
      final group = Group.fromMap(full);
      final joined = group.copyWith(
        memberIds: [...group.memberIds, 'uid_ata'],
        hiddenByUserIds: const [],
      );
      expect(joined.memberIds.last, 'uid_ata');
      expect(joined.hiddenByUserIds, isEmpty);
      expect(joined.name, group.name);
      expect(joined.tripIds, group.tripIds);
      expect(() => joined.memberIds.add('x'), throwsUnsupportedError);
      expect(group.copyWith(clearCreatedAt: true).createdAt, isNull);
      expect(joined, isNot(group));
    });

    test('the group store keeps exposing the shared result enums', () {
      expect(store.InviteResult.added, InviteResult.added);
      expect(store.JoinResult.joined, JoinResult.joined);
    });
  });

  group('UserPreferences', () {
    test('defaults match a fresh install', () {
      const prefs = UserPreferences.defaults();
      expect(prefs.themeMode, ThemeMode.system);
      expect(prefs.languageCode, 'en');
      expect(prefs.notificationsEnabled, isTrue);
      expect(prefs.defaultCurrencyCode, 'EUR');
      expect(UserPreferences.fromMap(const {}), prefs);
    });

    test('parses and formats every theme mode', () {
      for (final mode in ThemeMode.values) {
        final text = UserPreferences.formatThemeMode(mode);
        expect(UserPreferences.parseThemeMode(text), mode);
      }
      expect(UserPreferences.parseThemeMode(' DARK '), ThemeMode.dark);
    });

    test('unknown or broken values fall back to defaults', () {
      final prefs = UserPreferences.fromMap({
        'themeMode': 'sepia',
        'languageCode': 'fr',
        'notificationsEnabled': 'maybe',
        'defaultCurrencyCode': 'JPY',
      });
      expect(prefs, const UserPreferences.defaults());
      expect(UserPreferences.parseThemeMode(null), ThemeMode.system);
      expect(UserPreferences.parseThemeMode(3), ThemeMode.system);
    });

    test('normalizes case and reads stringly-typed booleans', () {
      final prefs = UserPreferences.fromMap({
        'themeMode': 'Light',
        'languageCode': ' TR ',
        'notificationsEnabled': 'false',
        'defaultCurrencyCode': 'try',
      });
      expect(prefs.themeMode, ThemeMode.light);
      expect(prefs.languageCode, 'tr');
      expect(prefs.notificationsEnabled, isFalse);
      expect(prefs.defaultCurrencyCode, 'TRY');
    });

    test('toMap and fromMap round-trip, including JSON names', () {
      const prefs = UserPreferences(
        themeMode: ThemeMode.dark,
        languageCode: 'tr',
        notificationsEnabled: false,
        defaultCurrencyCode: 'GBP',
      );
      expect(prefs.toMap(), {
        'themeMode': 'dark',
        'languageCode': 'tr',
        'notificationsEnabled': false,
        'defaultCurrencyCode': 'GBP',
      });
      expect(UserPreferences.fromMap(prefs.toMap()), prefs);
      expect(UserPreferences.fromJson(prefs.toJson()), prefs);
      expect(UserPreferences.fromMap(prefs.toMap()).hashCode, prefs.hashCode);
    });

    test('copyWith replaces only the given fields', () {
      const prefs = UserPreferences.defaults();
      final changed = prefs.copyWith(themeMode: ThemeMode.dark);
      expect(changed.themeMode, ThemeMode.dark);
      expect(changed.languageCode, prefs.languageCode);
      expect(changed.notificationsEnabled, prefs.notificationsEnabled);
      expect(changed.defaultCurrencyCode, prefs.defaultCurrencyCode);
      expect(changed, isNot(prefs));
    });
  });
}
