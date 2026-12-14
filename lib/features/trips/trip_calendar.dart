import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../data/demo_models.dart';
import '../../models/transport_option.dart';
import 'trip_format.dart';

/// Builds an iCalendar (.ics, RFC 5545) file of a trip that phone and
/// desktop calendars can import:
///
/// - one all-day event per city stop, from arrival to departure day;
/// - one timed event per leg for its cheapest saved transport option.
///
/// Event UIDs are stable, so importing the file again updates the events
/// instead of adding copies in calendars that support it.
String buildTripCalendar(
  Trip trip,
  List<RouteLeg> legs, {
  required DateTime now,
}) {
  final lines = <String>[
    'BEGIN:VCALENDAR',
    'VERSION:2.0',
    'PRODID:-//TripMate//Trip export//EN',
    'CALSCALE:GREGORIAN',
    'METHOD:PUBLISH',
    'X-WR-CALNAME:${_text(trip.title)}',
  ];
  final stamp = _utc(now);

  for (final stop in trip.stops) {
    lines.addAll([
      'BEGIN:VEVENT',
      'UID:${trip.id}-${stop.id}@tripmate',
      'DTSTAMP:$stamp',
      'DTSTART;VALUE=DATE:${_date(stop.arrival)}',
      // The end of an all-day event is exclusive, so add a day to include
      // the departure day as the app shows it.
      'DTEND;VALUE=DATE:${_date(stop.departure.add(const Duration(days: 1)))}',
      'SUMMARY:${_text('${stop.name} · ${trip.title}')}',
      if (stop.hotelAddress.isNotEmpty) 'LOCATION:${_text(stop.hotelAddress)}',
      if (stop.hotelName.isNotEmpty)
        'DESCRIPTION:${_text('Hotel: ${stop.hotelName}')}',
      'TRANSP:TRANSPARENT',
      'END:VEVENT',
    ]);
  }

  for (final leg in legs) {
    final option = leg.cheapest;
    if (option == null) continue;
    final end = option.departure.add(Duration(minutes: option.durationMinutes));
    final company = option.company.isEmpty ? '' : ' · ${option.company}';
    lines.addAll([
      'BEGIN:VEVENT',
      'UID:${trip.id}-${option.id}@tripmate',
      'DTSTAMP:$stamp',
      'DTSTART:${_utc(option.departure)}',
      'DTEND:${_utc(end)}',
      'SUMMARY:${_text('${option.mode.label} ${leg.from.name} → ${leg.to.name}$company')}',
      'LOCATION:${_text(leg.from.name)}',
      'DESCRIPTION:${_text('Cheapest saved option: '
      '${TripFormat.money(option.priceMinor, trip.currencyCode)} · '
      '${TripFormat.duration(option.durationMinutes)}')}',
      'END:VEVENT',
    ]);
  }

  lines.add('END:VCALENDAR');
  return '${lines.map(_fold).join('\r\n')}\r\n';
}

/// A file name such as `interrail-summer.ics` for [title].
String tripCalendarFileName(String title) {
  var text = title.replaceAll('İ', 'i').replaceAll('I', 'i').toLowerCase();
  _ascii.forEach((from, to) => text = text.replaceAll(from, to));
  final slug = text
      .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
  return '${slug.isEmpty ? 'trip' : slug}.ics';
}

/// Opens the share sheet with the trip's .ics file, so it can be opened in
/// a calendar app, saved or sent. Returns false when sharing is not
/// available on this device.
Future<bool> shareTripCalendar(
  Trip trip,
  List<RouteLeg> legs, {
  Rect? origin,
}) async {
  final name = tripCalendarFileName(trip.title);
  final file = XFile.fromData(
    utf8.encode(buildTripCalendar(trip, legs, now: DateTime.now())),
    mimeType: 'text/calendar',
    name: name,
  );
  final result = await SharePlus.instance.share(
    ShareParams(
      files: [file],
      fileNameOverrides: [name],
      subject: '${trip.title} calendar',
      sharePositionOrigin: origin,
    ),
  );
  return result.status != ShareResultStatus.unavailable;
}

/// Letters common in trip names, written without accents for file names.
const _ascii = {
  'ç': 'c', 'ğ': 'g', 'ı': 'i', 'ö': 'o', 'ş': 's', 'ü': 'u', //
  'á': 'a', 'à': 'a', 'â': 'a', 'ä': 'a', 'é': 'e', 'è': 'e', 'ê': 'e',
  'í': 'i', 'î': 'i', 'ó': 'o', 'ô': 'o', 'ú': 'u', 'û': 'u', 'ñ': 'n',
  'č': 'c', 'ć': 'c', 'š': 's', 'ž': 'z', 'đ': 'd', 'ř': 'r', 'ě': 'e',
};

String _two(int n) => n.toString().padLeft(2, '0');

/// 20270712
String _date(DateTime d) => '${d.year}${_two(d.month)}${_two(d.day)}';

/// 20270714T053000Z
String _utc(DateTime time) {
  final t = time.toUtc();
  return '${_date(t)}T${_two(t.hour)}${_two(t.minute)}${_two(t.second)}Z';
}

/// Escapes a TEXT value: backslash, semicolon, comma and line breaks.
String _text(String value) => value
    .replaceAll(r'\', r'\\')
    .replaceAll(';', r'\;')
    .replaceAll(',', r'\,')
    .replaceAll(RegExp(r'\r\n|\r|\n'), r'\n');

/// Folds a content line longer than 75 bytes into continuation lines that
/// start with a space, never splitting a UTF-8 character.
String _fold(String line) {
  if (utf8.encode(line).length <= 75) return line;
  final parts = <String>[];
  final current = StringBuffer();
  var bytes = 0;
  var limit = 75;
  for (final rune in line.runes) {
    final char = String.fromCharCode(rune);
    final size = utf8.encode(char).length;
    if (bytes + size > limit) {
      parts.add(current.toString());
      current.clear();
      bytes = 0;
      limit = 74; // the leading space counts too
    }
    current.write(char);
    bytes += size;
  }
  parts.add(current.toString());
  return parts.join('\r\n ');
}
