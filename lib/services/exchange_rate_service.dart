import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'response_cache.dart';
import 'service_exception.dart';

/// How much one unit of a currency is worth in another. [savedAt] is set when
/// the rate could not be refreshed and an earlier answer is used instead.
typedef ExchangeRate = ({double value, DateTime? savedAt});

/// Looks up how many units of one currency one unit of another is worth.
abstract interface class ExchangeRateService {
  /// Units of [to] per one unit of [from], for example 1.0756 for CHF → EUR.
  Future<ExchangeRate> rate(String from, String to);
}

/// [ExchangeRateService] backed by the free Frankfurter API, which publishes
/// the European Central Bank reference rates once per working day and needs
/// no API key. Rates are kept in memory for the rest of the session, and the
/// last one of each currency pair is saved on the device for when a request
/// fails.
class FrankfurterExchangeRateService implements ExchangeRateService {
  FrankfurterExchangeRateService({
    this._client,
    this._saved = const ResponseCache(),
  });

  final http.Client? _client;
  final ResponseCache _saved;
  final _cache = <String, double>{};

  static const _timeout = Duration(seconds: 8);

  @override
  Future<ExchangeRate> rate(String from, String to) async {
    final base = from.toUpperCase();
    final target = to.toUpperCase();
    if (base == target) return (value: 1.0, savedAt: null);
    final key = '$base>$target';
    final cached = _cache[key];
    if (cached != null) return (value: cached, savedAt: null);

    final uri = Uri.https('api.frankfurter.dev', '/v1/latest', {
      'base': base,
      'symbols': target,
    });
    try {
      final client = _client ?? http.Client();
      final response = await client.get(uri).timeout(_timeout);
      if (_client == null) client.close();
      if (response.statusCode != 200) throw const FormatException();
      final body = jsonDecode(response.body);
      final rates = body is Map ? body['rates'] : null;
      final value = rates is Map ? rates[target] : null;
      if (value is! num || value <= 0) throw const FormatException();
      final rate = _cache[key] = value.toDouble();
      await _saved.save('rate_$key', {'rate': rate});
      return (value: rate, savedAt: null);
    } catch (error) {
      final saved = await _saved.load('rate_$key');
      final value = saved?.data['rate'];
      if (saved != null && value is num && value > 0) {
        return (value: value.toDouble(), savedAt: saved.savedAt);
      }
      throw DataServiceException(
        'Could not load the $base → $target rate. Enter it yourself.',
        cause: error,
      );
    }
  }
}

/// [amountMinor] converted with [rate] and rounded to the nearest cent.
int convertMinor(int amountMinor, double rate) => (amountMinor * rate).round();

/// Converts each share with [rate] so the converted shares add up to exactly
/// [totalMinor]: every share is rounded down first, then the cents left over
/// go to the shares that lost the most in rounding (ties by member ID).
Map<String, int> convertShares(
  Map<String, int> sharesMinorById,
  double rate,
  int totalMinor,
) {
  final exact = {
    for (final entry in sharesMinorById.entries) entry.key: entry.value * rate,
  };
  final result = {
    for (final entry in exact.entries) entry.key: entry.value.floor(),
  };
  var leftover = totalMinor - result.values.fold(0, (sum, v) => sum + v);
  final byRemainder = exact.keys.toList()
    ..sort((a, b) {
      final diff = (exact[b]! - result[b]!).compareTo(exact[a]! - result[a]!);
      return diff != 0 ? diff : a.compareTo(b);
    });
  for (var i = 0; leftover > 0 && byRemainder.isNotEmpty; i++) {
    final id = byRemainder[i % byRemainder.length];
    result[id] = result[id]! + 1;
    leftover--;
  }
  for (var i = 0; leftover < 0 && byRemainder.isNotEmpty; i++) {
    final id = byRemainder[byRemainder.length - 1 - i % byRemainder.length];
    if (result[id]! > 0) {
      result[id] = result[id]! - 1;
      leftover++;
    }
  }
  return result;
}

/// Parses a rate typed by the user, such as `1.0756`. Only a dot is
/// accepted as the decimal separator; returns null for anything that is not
/// a positive number.
double? parseExchangeRate(String text) {
  final value = text.trim();
  if (!RegExp(r'^\d+(\.\d{1,6})?$').hasMatch(value)) return null;
  final rate = double.tryParse(value);
  return rate == null || rate <= 0 ? null : rate;
}

/// A rate shown in a form field: up to 6 decimals, no trailing zeros.
String formatExchangeRate(double rate) {
  var text = rate.toStringAsFixed(6);
  text = text.replaceFirst(RegExp(r'0+$'), '');
  return text.endsWith('.') ? text.substring(0, text.length - 1) : text;
}
