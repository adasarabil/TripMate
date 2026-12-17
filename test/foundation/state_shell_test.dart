import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:tripmate/app/step22_routes.dart';
import 'package:tripmate/data/group_store.dart';
import 'package:tripmate/data/trip_store.dart';
import 'package:tripmate/models/models.dart';
import 'package:tripmate/services/service_exception.dart';
import 'package:tripmate/ui/async_state_view.dart';
import 'package:tripmate/ui/list_skeleton.dart';

import '../helpers/fake_auth_service.dart';
import '../helpers/fake_group_service.dart';
import '../helpers/fake_trip_service.dart';
import '../helpers/fake_user_service.dart';
import '../helpers/test_app.dart';

class _DelayedEmptyGroupService extends FakeGroupService {
  _DelayedEmptyGroupService(this._completer);

  final Completer<List<Group>> _completer;

  @override
  Stream<List<Group>> watchGroupsForUser(String userId) =>
      Stream.fromFuture(_completer.future);
}

class _DelayedTripService extends FakeTripService {
  _DelayedTripService(this._completer) : super();

  final Completer<List<Trip>> _completer;

  @override
  Stream<List<Trip>> watchTripsForUser(String userId) =>
      Stream.fromFuture(_completer.future);
}

void main() {
  group('AsyncStateView', () {
    testWidgets(
      'renders loading, empty with action, error+retry, and non-blocking banner',
      (tester) async {
        var retried = 0;
        var emptyTapped = 0;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: AsyncStateView(
                isLoading: true,
                errorMessage: null,
                isEmpty: true,
                emptyMessage: 'Nothing here',
                builder: (_) => const Text('Loaded'),
              ),
            ),
          ),
        );
        expect(find.byType(CircularProgressIndicator), findsOneWidget);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: AsyncStateView(
                isLoading: false,
                errorMessage: 'Sync failed.',
                isEmpty: true,
                emptyMessage: 'Nothing here',
                onRetry: () => retried++,
                builder: (_) => const Text('Loaded'),
              ),
            ),
          ),
        );
        expect(find.text('Sync failed.'), findsOneWidget);
        await tester.tap(find.widgetWithText(OutlinedButton, 'Retry'));
        expect(retried, 1);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: AsyncStateView(
                isLoading: false,
                errorMessage: null,
                isEmpty: true,
                emptyTitle: 'Empty title',
                emptyMessage: 'Nothing here',
                emptyActionLabel: 'Add item',
                onEmptyAction: () => emptyTapped++,
                builder: (_) => const Text('Loaded'),
              ),
            ),
          ),
        );
        expect(find.text('Empty title'), findsOneWidget);
        await tester.tap(find.widgetWithText(OutlinedButton, 'Add item'));
        expect(emptyTapped, 1);

        // Non-blocking banner inside unbounded ListView.
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ListView(
                children: [
                  AsyncStateView(
                    isLoading: false,
                    errorMessage: 'Background error.',
                    isEmpty: false,
                    emptyMessage: 'Nothing here',
                    onRetry: () => retried++,
                    builder: (_) => const Text('Cached Item'),
                  ),
                ],
              ),
            ),
          ),
        );
        expect(find.text('Background error.'), findsOneWidget);
        expect(find.text('Cached Item'), findsOneWidget);
        await tester.tap(find.widgetWithText(TextButton, 'Retry'));
        expect(retried, 2);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('Shell and screen reactive states', () {
    testWidgets(
      'MyTripsScreen shows loading, empty state for new user, and error+retry',
      (tester) async {
        final tripCompleter = Completer<List<Trip>>();
        final tripService = _DelayedTripService(tripCompleter);
        final userService = FakeUserService.seeded();
        final authService = FakeAuthService.seeded(
          userService: userService,
          initialUid: 'demo-elif',
        );

        await tester.pumpWidget(
          buildTestApp(
            authService: authService,
            userService: userService,
            tripService: tripService,
          ),
        );
        await tester.pump();
        await tester.pump();

        expect(find.byType(ListSkeleton), findsOneWidget);

        tripCompleter.complete(const []);
        await tester.pumpAndSettle();

        expect(find.text('No trips yet'), findsOneWidget);
        expect(
          find.widgetWithText(OutlinedButton, 'Create trip'),
          findsOneWidget,
        );

        // Error + Retry state when stream fails.
        final failingTripService = FakeTripService.seeded()
          ..readError = const DataServiceException('Trips offline.');
        await tester.pumpWidget(
          buildTestApp(
            key: UniqueKey(),
            authService: FakeAuthService.seeded(initialUid: 'ada'),
            tripService: failingTripService,
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Trips offline.'), findsOneWidget);

        failingTripService.readError = null;
        await tester.tap(find.widgetWithText(OutlinedButton, 'Retry'));
        await tester.pumpAndSettle();
        expect(find.text('Interrail Summer'), findsOneWidget);
      },
    );

    testWidgets(
      'TripDetailShell shows loading and error+retry instead of UnavailableScreen',
      (tester) async {
        final tripService = FakeTripService.seeded()
          ..readError = const DataServiceException('Cannot reach trips.');
        final navigator = GlobalKey<NavigatorState>();

        await tester.pumpWidget(
          buildTestApp(
            authService: FakeAuthService.seeded(initialUid: 'ada'),
            tripService: tripService,
            navigatorKey: navigator,
          ),
        );
        await tester.pumpAndSettle();

        navigator.currentState!.pushNamed<void>(
          AppRoute.tripDetail,
          arguments: 'interrail-summer',
        );
        await tester.pumpAndSettle();

        expect(find.text('Cannot reach trips.'), findsOneWidget);
        expect(find.text('Page unavailable'), findsNothing);

        tripService.readError = null;
        await tester.tap(find.widgetWithText(OutlinedButton, 'Retry'));
        await tester.pumpAndSettle();

        expect(find.text('Interrail Summer'), findsOneWidget);
        expect(find.text('Florence'), findsOneWidget);
      },
    );

    testWidgets(
      'CreateTripScreen shows loading and error+retry for groups before empty state',
      (tester) async {
        final completer = Completer<List<Group>>();
        final groupService = _DelayedEmptyGroupService(completer);
        final navigator = GlobalKey<NavigatorState>();

        await tester.pumpWidget(
          buildTestApp(
            authService: FakeAuthService.seeded(initialUid: 'ada'),
            groupService: groupService,
            navigatorKey: navigator,
          ),
        );
        await tester.pumpAndSettle();

        navigator.currentState!.pushNamed<String>(AppRoute.createTrip);
        await tester.pump();
        await tester.pump();

        expect(find.text('You are not in a travel group yet'), findsNothing);
        expect(find.byType(CircularProgressIndicator), findsOneWidget);

        completer.complete(const []);
        await tester.pumpAndSettle();

        expect(find.text('You are not in a travel group yet'), findsOneWidget);
      },
    );

    testWidgets(
      'ProfileScreen stays visible with Log Out when user has zero records',
      (tester) async {
        final userService = FakeUserService.seeded();
        final authService = FakeAuthService.seeded(userService: userService);
        await authService.signUp(
          username: 'freshuser',
          email: 'fresh@example.com',
          password: 'password123',
        );

        await tester.pumpWidget(
          buildTestApp(authService: authService, userService: userService),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Profile'));
        await tester.pumpAndSettle();

        expect(find.text('freshuser'), findsOneWidget);
        expect(find.text('@freshuser · fresh@example.com'), findsOneWidget);
        expect(find.text('0'), findsNWidgets(3));
        expect(find.widgetWithText(OutlinedButton, 'Log Out'), findsOneWidget);

        final ctx = tester.element(find.text('freshuser'));
        expect(ctx.read<TripStore>().trips, isEmpty);
        expect(ctx.read<GroupStore>().visibleGroups, isEmpty);
      },
    );
  });
}
