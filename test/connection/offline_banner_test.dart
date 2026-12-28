import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:tripmate/data/connection_store.dart';
import 'package:tripmate/ui/offline_banner.dart';

import '../helpers/fake_connection_service.dart';

void main() {
  late FakeConnectionService service;
  late ConnectionStore store;

  setUp(() {
    service = FakeConnectionService();
    store = ConnectionStore(
      service: service,
      offlineDelay: const Duration(seconds: 3),
      now: () => DateTime(2027, 7, 1, 14, 5),
    );
  });

  tearDown(() => store.dispose());

  Future<void> pumpBanner(WidgetTester tester) async {
    await tester.pumpWidget(
      ChangeNotifierProvider<ConnectionStore>.value(
        value: store,
        child: MaterialApp(
          builder: (context, child) => OfflineBanner(child: child!),
          home: const Scaffold(body: Text('Trips')),
        ),
      ),
    );
    store.bindUser('u1');
    await tester.pump();
  }

  testWidgets('shows nothing while online', (tester) async {
    await pumpBanner(tester);

    expect(find.byKey(const Key('offline-banner-text')), findsNothing);
    expect(find.text('Trips'), findsOneWidget);
  });

  testWidgets('shows the offline strip, then syncing, then hides', (
    tester,
  ) async {
    await pumpBanner(tester);

    service.setOnline(false);
    await tester.pump(const Duration(seconds: 3));
    expect(find.textContaining("You're offline"), findsOneWidget);
    // With the day, because the app can stay open for longer than one.
    expect(find.textContaining('data from 1 Jul, 14:05.'), findsOneWidget);
    expect(find.text('Trips'), findsOneWidget);

    service.holdPendingWrites();
    service.setOnline(true);
    // One pump delivers the stream event, the next one rebuilds the banner.
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('Syncing your changes'), findsOneWidget);

    service.finishPendingWrites();
    await tester.pump();
    expect(find.byKey(const Key('offline-banner-text')), findsNothing);
  });
}
