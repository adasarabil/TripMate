import 'package:cloud_firestore/cloud_firestore.dart' show Timestamp;
import 'package:flutter_test/flutter_test.dart';
import 'package:tripmate/models/models.dart';

void main() {
  group('model_parsers', () {
    test('parseString and parseOptionalString handle null, blanks, and wrong types', () {
      expect(parseString('  Rome  '), 'Rome');
      expect(parseString('   ', fallback: 'EUR'), 'EUR');
      expect(parseString(null, fallback: 'EUR'), 'EUR');
      expect(parseString(123, fallback: 'EUR'), 'EUR');
      expect(parseString(true, fallback: 'EUR'), 'EUR');
      expect(parseString(const ['a'], fallback: 'EUR'), 'EUR');
      expect(parseString(const {'a': 1}, fallback: 'EUR'), 'EUR');
      expect(parseString(null), '');

      expect(parseOptionalString('  Florence  '), 'Florence');
      expect(parseOptionalString(''), isNull);
      expect(parseOptionalString('   \t\n '), isNull);
      expect(parseOptionalString(null), isNull);
      expect(parseOptionalString(42), isNull);
      expect(parseOptionalString(false), isNull);
    });

    test(
      'parseInt handles int, double, numeric strings, and invalid inputs',
      () {
        expect(parseInt(42), 42);
        expect(parseInt(-15), -15);
        expect(parseInt(2400.0), 2400);
        expect(parseInt(19.6), 20);
        expect(parseInt('350'), 350);
        expect(parseInt('  1200.0  '), 1200);
        expect(parseInt('not-a-number', fallback: 7), 7);
        expect(parseInt('', fallback: 7), 7);
        expect(parseInt(double.nan, fallback: 7), 7);
        expect(parseInt(double.infinity, fallback: 7), 7);
        expect(parseInt(double.negativeInfinity, fallback: 7), 7);
        expect(parseInt(null, fallback: 7), 7);
        expect(parseInt(true, fallback: 7), 7);
        expect(parseInt(const <String, dynamic>{}, fallback: 7), 7);
      },
    );

    test(
      'parseBool handles bool, 0/1, string variants, and invalid inputs',
      () {
        expect(parseBool(true), isTrue);
        expect(parseBool(false, fallback: true), isFalse);
        expect(parseBool(1), isTrue);
        expect(parseBool(0, fallback: true), isFalse);
        expect(parseBool('TRUE'), isTrue);
        expect(parseBool(' false ', fallback: true), isFalse);
        expect(parseBool('1'), isTrue);
        expect(parseBool('0', fallback: true), isFalse);
        expect(parseBool(2, fallback: true), isTrue);
        expect(parseBool('yes', fallback: false), isFalse);
        expect(parseBool(null, fallback: true), isTrue);
      },
    );

    test(
      'formatDateOnly and parseDateOnly preserve calendar days as local dates',
      () {
        final parsed = parseDateOnly('2027-07-12');
        expect(parsed, DateTime(2027, 7, 12));
        expect(parsed.isUtc, isFalse);
        expect(parsed.hour, 0);
        expect(parsed.minute, 0);
        expect(parsed.second, 0);
        expect(formatDateOnly(parsed), '2027-07-12');
        expect(formatDateOnly(DateTime(2026, 4, 5)), '2026-04-05');

        final utcInstant = DateTime.utc(2027, 7, 12, 12, 30);
        final expectedLocalDay = utcInstant.toLocal();
        final expectedDateOnly = DateTime(
          expectedLocalDay.year,
          expectedLocalDay.month,
          expectedLocalDay.day,
        );

        expect(parseDateOnly(utcInstant), expectedDateOnly);
        expect(parseDateOnly(utcInstant).isUtc, isFalse);
        expect(parseDateOnly(Timestamp.fromDate(utcInstant)), expectedDateOnly);
        expect(parseDateOnly(utcInstant.toIso8601String()), expectedDateOnly);
        expect(
          parseDateOnly(utcInstant.millisecondsSinceEpoch),
          expectedDateOnly,
        );

        expect(parseDateOnly(null), DateTime(2000, 1, 1));
        expect(parseDateOnly('invalid'), DateTime(2000, 1, 1));
        expect(parseDateOnly('2027-02-30'), DateTime(2000, 1, 1));
        expect(parseDateOnly('2027-13-01'), DateTime(2000, 1, 1));
        expect(
          parseDateOnly(false, fallback: DateTime(2025, 3, 4)),
          DateTime(2025, 3, 4),
        );
      },
    );

    test(
      'formatDateTimeUtc and parseDateTime convert timestamps to local time',
      () {
        final localTime = DateTime(2027, 7, 12, 14, 30, 15);
        final encoded = formatDateTimeUtc(localTime);
        expect(encoded.endsWith('Z'), isTrue);

        final decoded = parseDateTime(encoded);
        expect(decoded.isUtc, isFalse);
        expect(decoded, localTime);

        final utcTime = DateTime.utc(2027, 7, 14, 5, 30);
        expect(parseDateTime(utcTime), utcTime.toLocal());
        expect(parseDateTime(utcTime).isUtc, isFalse);
        expect(parseDateTime(Timestamp.fromDate(utcTime)), utcTime.toLocal());
        expect(
          parseDateTime(utcTime.millisecondsSinceEpoch),
          utcTime.toLocal(),
        );

        expect(parseOptionalDateTime(null), isNull);
        expect(parseOptionalDateTime('  '), isNull);
        expect(parseOptionalDateTime('not-a-timestamp'), isNull);
        expect(parseOptionalDateTime(true), isNull);
        expect(parseOptionalDateTime(999999999999999999), isNull);

        expect(
          parseDateTime(null),
          DateTime.fromMillisecondsSinceEpoch(0).toLocal(),
        );
        expect(parseDateTime('bad', fallback: utcTime), utcTime.toLocal());
        expect(parseDateTime('bad', fallback: utcTime).isUtc, isFalse);
      },
    );

    test(
      'parseStringList filters invalid elements and returns unmodifiable list',
      () {
        expect(parseStringList(null), isEmpty);
        expect(parseStringList('not-a-list'), isEmpty);
        expect(parseStringList(42), isEmpty);

        final list = parseStringList(['  ada ', 123, null, '', '   ', 'emre']);
        expect(list, ['ada', 'emre']);
        expect(() => list.add('naz'), throwsUnsupportedError);
      },
    );

    test(
      'parseStringIntMap parses numeric values and returns unmodifiable map',
      () {
        expect(parseStringIntMap(null), isEmpty);
        expect(parseStringIntMap(const ['a']), isEmpty);

        final map = parseStringIntMap(<Object?, Object?>{
          'ada': 2400,
          'naz': 2400.0,
          'emre': '2400',
          'badValue': 'abc',
          'nullValue': null,
          '   ': 100,
          99: 500,
        });
        expect(map, {'ada': 2400, 'naz': 2400, 'emre': 2400});
        expect(() => map['ata'] = 100, throwsUnsupportedError);
      },
    );

    test(
      'parseMap safely normalizes dynamic maps and ignores non-string keys',
      () {
        expect(parseMap(null), isEmpty);
        expect(parseMap(const [1, 2]), isEmpty);

        final raw = <Object?, Object?>{
          'id': 'rome',
          'rating': 5,
          123: 'ignored',
        };
        expect(parseMap(raw), {'id': 'rome', 'rating': 5});
      },
    );
  });

  group('AppUser', () {
    test('handles empty, null, and wrong-type maps without throwing', () {
      final fromEmpty = AppUser.fromMap(const {});
      expect(fromEmpty.id, '');
      expect(fromEmpty.username, '');
      expect(fromEmpty.usernameLower, '');
      expect(fromEmpty.displayName, 'TripMate User');
      expect(fromEmpty.email, '');
      expect(fromEmpty.defaultCurrencyCode, 'EUR');
      expect(fromEmpty.createdAt, isNull);
      expect(fromEmpty.firstName, 'TripMate');
      expect(fromEmpty.initial, 'T');

      final fromWrongTypes = AppUser.fromMap({
        'id': 123,
        'username': false,
        'usernameLower': 456,
        'displayName': const [],
        'email': const {'a': 1},
        'defaultCurrencyCode': 99,
        'createdAt': 'not-a-date',
      }, id: 'uid_fallback');
      expect(fromWrongTypes.id, 'uid_fallback');
      expect(fromWrongTypes.displayName, 'TripMate User');
      expect(fromWrongTypes.defaultCurrencyCode, 'EUR');
      expect(fromWrongTypes.createdAt, isNull);
    });

    test('falls back displayName to username when displayName is missing', () {
      final user = AppUser.fromMap({
        'id': 'uid_1',
        'username': 'EmreTutal',
        'email': 'emre@example.com',
      });
      expect(user.displayName, 'EmreTutal');
      expect(user.usernameLower, 'emretutal');
      expect(user.firstName, 'EmreTutal');
      expect(user.initial, 'E');
    });

    test('supports full toMap/fromMap and toJson/fromJson round-trip', () {
      final createdAt = DateTime(2026, 12, 1, 13, 0);
      final user = AppUser(
        id: 'uid_123',
        username: 'AdaSarabil',
        displayName: 'Ada Derviş Sarabil',
        email: 'ada@example.com',
        defaultCurrencyCode: 'TRY',
        createdAt: createdAt,
      );

      final map = user.toMap();
      expect(map['id'], 'uid_123');
      expect(map['username'], 'AdaSarabil');
      expect(map['usernameLower'], 'adasarabil');
      expect(map['displayName'], 'Ada Derviş Sarabil');
      expect(map['email'], 'ada@example.com');
      expect(map['defaultCurrencyCode'], 'TRY');
      expect(map['createdAt'], formatDateTimeUtc(createdAt));

      final fromMap = AppUser.fromMap(map);
      expect(fromMap, user);
      expect(fromMap.hashCode, user.hashCode);
      expect(fromMap.createdAt?.isUtc, isFalse);

      final fromJson = AppUser.fromJson(user.toJson());
      expect(fromJson, user);
    });

    test(
      'firstName and initial handle multi-word, Turkish, and blank names',
      () {
        const turkish = AppUser(
          id: 'u1',
          username: 'cinarkaya',
          displayName: '  Çınar   Kaya ',
          email: 'cinar@example.com',
        );
        expect(turkish.firstName, 'Çınar');
        expect(turkish.initial, 'Ç');

        const usernameOnly = AppUser(
          id: 'u2',
          username: 'naz_z',
          displayName: '   ',
          email: 'naz@example.com',
        );
        expect(usernameOnly.firstName, 'naz_z');
        expect(usernameOnly.initial, 'N');

        const blank = AppUser(
          id: 'u3',
          username: '   ',
          displayName: '',
          email: '',
        );
        expect(blank.firstName, 'TripMate');
        expect(blank.initial, 'T');
      },
    );

    test('copyWith updates usernameLower and supports clearing createdAt', () {
      final original = AppUser(
        id: 'u1',
        username: 'OldName',
        displayName: 'Old Name',
        email: 'old@example.com',
        createdAt: DateTime(2026, 12, 1, 10),
      );
      final updated = original.copyWith(
        username: 'NewName',
        defaultCurrencyCode: 'USD',
        clearCreatedAt: true,
      );
      expect(updated.username, 'NewName');
      expect(updated.usernameLower, 'newname');
      expect(updated.defaultCurrencyCode, 'USD');
      expect(updated.createdAt, isNull);
      expect(updated, isNot(original));
    });

    test('AppUser supports const construction with canonical helpers', () {
      const ada = AppUser(
        id: 'ada',
        username: 'adasarabil',
        displayName: 'Ada Derviş Sarabil',
        email: 'ada@example.com',
      );
      expect(ada.firstName, 'Ada');
      expect(ada.initial, 'A');
      expect(ada.usernameLower, 'adasarabil');
      expect(ada.defaultCurrencyCode, 'EUR');
    });
  });
}
