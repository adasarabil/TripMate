import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:tripmate/data/trip_store.dart';
import 'package:tripmate/features/trips/trip_calendar.dart';

import '../helpers/fake_trip_service.dart';

const _trip = 'interrail-summer';

void main() {
  late FakeTripService service;
  late TripStore store;

  setUp(() async {
    service = FakeTripService.seeded();
    store = TripStore(service: service)
      ..bindUser('ada')
      ..bindTripTransport(_trip);
    await pumpEventQueue();
  });

  tearDown(() {
    store.dispose();
    service.dispose();
  });

  String build() => buildTripCalendar(
    store.byId(_trip)!,
    store.legsOf(_trip),
    now: DateTime.utc(2026, 12, 14, 9, 30),
  );

  /// The content lines of the file with folded lines joined again.
  List<String> unfolded(String ics) =>
      ics.replaceAll('\r\n ', '').split('\r\n')..removeLast();

  test('has one all-day event per stop and one per priced leg', () {
    final ics = build();
    expect(ics, startsWith('BEGIN:VCALENDAR\r\nVERSION:2.0\r\n'));
    expect(ics, endsWith('END:VCALENDAR\r\n'));
    expect('BEGIN:VEVENT'.allMatches(ics), hasLength(3 + 2));

    final lines = unfolded(ics);
    // Rome: 12–14 Jul, so the exclusive end is the 15th.
    expect(lines, contains('UID:interrail-summer-rome@tripmate'));
    expect(lines, contains('DTSTART;VALUE=DATE:20270712'));
    expect(lines, contains('DTEND;VALUE=DATE:20270715'));
    expect(lines, contains('SUMMARY:Rome · Interrail Summer'));
    expect(lines, contains(r'LOCATION:Rome\, Italy'));
    expect(lines, contains('DTSTAMP:20261214T093000Z'));

    // The cheapest Rome → Florence option is the FlixBus bus.
    expect(lines, contains('SUMMARY:Bus Rome → Florence · FlixBus'));
    expect(lines, contains('DTSTART:20270714T053000Z'));
    expect(lines, contains('DTEND:20270714T084500Z'));
    expect(lines, contains('DESCRIPTION:Cheapest saved option: €19 · 3h 15m'));
  });

  test('legs without an option are left out', () async {
    await store.moveStop(_trip, 2, 0); // Venice → Rome has no options
    expect('BEGIN:VEVENT'.allMatches(build()), hasLength(3 + 1));
  });

  test('long lines are folded under 75 bytes without breaking UTF-8', () async {
    await store.saveStop(
      _trip,
      stopId: 'rome',
      name: 'Rome',
      arrival: DateTime(2027, 7, 12),
      departure: DateTime(2027, 7, 14),
      hotelName: 'Hôtel; with, special\ncharacters and a very long name ' * 2,
      hotelAddress: 'Via dei Fori Imperiali, 00186 Roma RM, Italia — çok uzun',
    );
    final ics = build();
    for (final line in ics.split('\r\n')) {
      expect(utf8.encode(line).length, lessThanOrEqualTo(75));
    }
    final description = unfolded(ics)
        .firstWhere((l) => l.startsWith('DESCRIPTION:Hotel'));
    expect(description, contains(r'Hôtel\; with\, special\ncharacters'));
  });

  test('file names are readable slugs', () {
    expect(tripCalendarFileName('Interrail Summer'), 'interrail-summer.ics');
    expect(tripCalendarFileName('  İzmir & Çeşme!! '), 'izmir-cesme.ics');
    expect(tripCalendarFileName('***'), 'trip.ics');
  });
}
