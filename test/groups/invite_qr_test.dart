import 'package:flutter_test/flutter_test.dart';
import 'package:tripmate/features/groups/invite_qr.dart';

void main() {
  test('reads the invite code from a scanned value', () {
    expect(inviteCodeFromScan('TRP-4K9X'), 'TRP-4K9X');
    expect(inviteCodeFromScan('  trp-iz3r \n'), 'TRP-IZ3R');
    expect(
      inviteCodeFromScan('Join “Interrail Gang” on TripMate with TRP-4K9X.'),
      'TRP-4K9X',
    );
    expect(inviteCodeFromScan('tripmate://join/TRP-7M2Q'), 'TRP-7M2Q');
  });

  test('values without an invite code give null', () {
    expect(inviteCodeFromScan(null), isNull);
    expect(inviteCodeFromScan(''), isNull);
    expect(inviteCodeFromScan('https://example.com'), isNull);
    expect(inviteCodeFromScan('TRP-'), isNull);
    expect(inviteCodeFromScan('XTRP-4K9X'), isNull);
  });
}
