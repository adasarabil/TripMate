import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tripmate/models/models.dart';
import 'package:tripmate/services/trip_draft_service.dart';

final _draft = TripDraft(
  title: 'Lisbon',
  groupId: 'interrail-gang',
  start: DateTime(2027, 7, 20),
  end: DateTime(2027, 7, 25),
  currencyCode: 'CHF',
  coverAsset: 'assets/images/trip_cover.png',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('a saved draft is loaded again after a restart', () async {
    await SharedPrefsTripDraftService().save('ada', _draft);
    // Drops the loaded values, so the next read comes from storage.
    SharedPreferences.resetStatic();
    expect(await SharedPrefsTripDraftService().load('ada'), _draft);
  });

  test('a cleared or emptied draft is gone', () async {
    final service = SharedPrefsTripDraftService();
    expect(await service.load('ada'), isNull);

    await service.save('ada', _draft);
    await service.clear('ada');
    expect(await service.load('ada'), isNull);

    await service.save('ada', _draft);
    await service.save('ada', const TripDraft());
    final prefs = await SharedPreferences.getInstance();
    expect(
      prefs.containsKey(SharedPrefsTripDraftService.keyFor('ada')),
      isFalse,
    );
  });

  test('each user only sees their own draft', () async {
    final service = SharedPrefsTripDraftService();
    await service.save('ada', _draft);
    expect(await service.load('naz'), isNull);

    await service.save('naz', const TripDraft(title: 'Oslo'));
    await service.clear('naz');
    expect(await service.load('ada'), _draft);
  });

  test(
    'empty, broken or wrong-typed saved data is treated as no draft',
    () async {
      for (final Object broken in [
        '',
        '{"title": "Lis',
        '[]',
        'null',
        '{}',
        42,
      ]) {
        SharedPreferences.setMockInitialValues({
          SharedPrefsTripDraftService.keyFor('ada'): broken,
        });
        expect(
          await SharedPrefsTripDraftService().load('ada'),
          isNull,
          reason: 'saved: $broken',
        );
      }
    },
  );

  test('broken fields are skipped and the rest is kept', () {
    final draft = TripDraft.fromMap(const {
      'title': 'Lisbon',
      'groupId': 7,
      'start': '2027-02-31',
      'end': '2027-07-25',
      'currencyCode': null,
    });
    expect(draft, TripDraft(title: 'Lisbon', end: DateTime(2027, 7, 25)));
  });
}
