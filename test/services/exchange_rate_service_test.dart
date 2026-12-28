import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tripmate/models/expense.dart';
import 'package:tripmate/services/exchange_rate_service.dart';
import 'package:tripmate/services/service_exception.dart';

void main() {
  group('conversion', () {
    test('amounts round to the nearest cent', () {
      expect(convertMinor(1000, 1.0756), 1076);
      expect(convertMinor(10000, 0.0025), 25); // HUF 100 → €0.25
      expect(convertMinor(1, 0.004), 0);
    });

    test('converted shares always add up to the converted total', () {
      const shares = {'ada': 3334, 'naz': 3333, 'ata': 3333};
      for (final rate in [1.0756, 0.0379, 26.347, 0.0025, 1.0]) {
        final total = convertMinor(10000, rate);
        final converted = convertShares(shares, rate, total);
        expect(converted.values.fold(0, (a, b) => a + b), total);
        expect(converted.keys, shares.keys);
        expect(converted.values.every((v) => v >= 0), isTrue);
      }
    });

    test('leftover cents go to the shares that lost the most', () {
      // 1.5 and 1.5 → floors 1 and 1, total 3: the tie goes by member ID.
      expect(convertShares({'b': 150, 'a': 150}, 0.01, 3), {'a': 2, 'b': 1});
    });

    test('rates parse with a dot only and format without trailing zeros', () {
      expect(parseExchangeRate('1.0756'), 1.0756);
      expect(parseExchangeRate(' 26 '), 26);
      expect(parseExchangeRate('1,07'), isNull);
      expect(parseExchangeRate('0'), isNull);
      expect(parseExchangeRate('-1'), isNull);
      expect(parseExchangeRate('1.1234567'), isNull);
      expect(formatExchangeRate(1.075600), '1.0756');
      expect(formatExchangeRate(26), '26');
      expect(formatExchangeRate(0.00252341), '0.002523');
    });
  });

  group('FrankfurterExchangeRateService', () {
    test('reads the rate, then answers from its cache', () async {
      var calls = 0;
      final client = MockClient((request) async {
        calls++;
        expect(request.url.host, 'api.frankfurter.dev');
        expect(request.url.queryParameters, {'base': 'CHF', 'symbols': 'EUR'});
        return http.Response(
          jsonEncode({
            'base': 'CHF',
            'rates': {'EUR': 1.0756},
          }),
          200,
        );
      });
      final service = FrankfurterExchangeRateService(client: client);
      expect((await service.rate('chf', 'EUR')).value, 1.0756);
      expect((await service.rate('CHF', 'eur')).value, 1.0756);
      expect(calls, 1);
    });

    test('the same currency is 1 without a request', () async {
      final client = MockClient((_) async => fail('no request expected'));
      final service = FrankfurterExchangeRateService(client: client);
      expect((await service.rate('EUR', 'EUR')).value, 1);
    });

    test('a failed or broken answer becomes a readable error', () async {
      for (final response in [
        http.Response('down', 500),
        http.Response('{"rates":{}}', 200),
        http.Response('not json', 200),
      ]) {
        final service = FrankfurterExchangeRateService(
          client: MockClient((_) async => response),
        );
        await expectLater(
          service.rate('HUF', 'EUR'),
          throwsA(
            isA<DataServiceException>().having(
              (e) => e.message,
              'message',
              'Could not load the HUF → EUR rate. Enter it yourself.',
            ),
          ),
        );
      }
    });
  });

  group('Expense in another currency', () {
    test('keeps what was paid and the fixed rate through a round trip', () {
      final expense = Expense(
        id: 'e1',
        tripId: 't1',
        description: 'Zurich lunch',
        amountMinor: 4840,
        paidByUserId: 'ada',
        sharesMinorById: const {'ada': 2420, 'naz': 2420},
        splitType: SplitType.equal,
        originalCurrencyCode: 'CHF',
        originalAmountMinor: 4500,
        exchangeRate: 1.0756,
      );
      final copy = Expense.fromMap(expense.toMap());
      expect(copy, expense);
      expect(copy.isForeign, isTrue);
    });

    test('older records and incomplete fields read as trip currency', () {
      final base = {
        'id': 'e1',
        'tripId': 't1',
        'description': 'Dinner',
        'amountMinor': 1000,
        'paidByUserId': 'ada',
        'sharesMinorById': {'ada': 1000},
        'splitType': 'equal',
      };
      expect(Expense.fromMap(base).isForeign, isFalse);
      // Security rules only accept these fields together, so an expense in
      // the trip currency must not write them at all.
      final map = Expense.fromMap(base).toMap();
      expect(map.containsKey('originalCurrencyCode'), isFalse);
      expect(map.containsKey('originalAmountMinor'), isFalse);
      expect(map.containsKey('exchangeRate'), isFalse);
      for (final partial in [
        {'originalCurrencyCode': 'CHF', 'originalAmountMinor': 900},
        {'originalCurrencyCode': 'CHF', 'exchangeRate': 1.1},
        {
          'originalCurrencyCode': 'CHF',
          'originalAmountMinor': 900,
          'exchangeRate': -1,
        },
      ]) {
        final expense = Expense.fromMap({...base, ...partial});
        expect(expense.isForeign, isFalse);
        expect(expense.originalCurrencyCode, isNull);
      }
      expect(
        Expense.fromMap({
          ...base,
          'originalCurrencyCode': 'chf',
          'originalAmountMinor': '900',
          'exchangeRate': '1.1',
        }).originalCurrencyCode,
        'CHF',
      );
    });
  });
}
