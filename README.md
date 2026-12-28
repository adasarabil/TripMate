# TripMate – Smart Travel Planner

TripMate is a collaborative multi-city travel planner built with Flutter and Firebase for **CS310 Mobile Application Development** at Sabancı University. Users authenticate with email and password, create and join travel groups, plan multi-city routes with transport comparisons, log shared expenses with settle-up balances, and record food and activity places alongside nearby recommendations.

## Group 39

| Member | Student ID |
|---|---|
| Ada Derviş Sarabil | 34362 |
| Naz Zağlı | 33968 |
| Ata Balcı | 32218 |
| Emre Tutal | 34004 |
| Arda Koçulu | 34367 |

## Core Features

1. **Email & password authentication** – sign up, log in, persistent sessions across restarts, and protected routes via Firebase Authentication.
2. **Multi-city trip planning** – create trips, add, edit, reorder, and remove city stops, and manage day-by-day itineraries.
3. **Transport options** – add bus, train, or flight options per route leg; highlights the cheapest option and computes total route cost.
4. **Travel groups & invite codes** – create groups, join via unique `TRP-XXXX` invite codes, invite members by username, leave groups, and remove members (owner-only).
5. **Shared expenses & settle-up** – add, edit, and delete expenses with equal (cent-accurate) or custom splits, live balances, and settle-up tracking.
6. **Place logs & nearby catalog** – log and rate food and activity places with notes and locations, and browse city-keyed nearby recommendations from Cloud Firestore.
7. **Persistent preferences** – theme mode, language, notifications, and default currency persisted with SharedPreferences (and default currency synced with the user profile in Firestore). The last open tab and an unfinished New Trip form are restored after the app is closed.

## Tech Stack & Architecture

- **Framework:** Flutter (`>=3.50.0`), Dart (`^3.14.0`)
- **Authentication:** Firebase Authentication (Email/Password)
- **Cloud Database:** Cloud Firestore (`tripmate-310`, `eur3`) with per-user & per-group Security Rules (`firestore.rules`)
- **Local Preferences:** SharedPreferences
- **State Management:** Provider (`MultiProvider` with reactive `AuthProvider`, `SettingsProvider`, `UserStore`, `GroupStore`, `TripStore`, `PlacesStore`, and `ExpenseStore`)

### Project Structure

```text
lib/
├── app/         # AuthGate, AuthScreen, MainShell, MyTripsScreen, TripDetailShell, routing & guards
├── models/      # Null-safe typed models with fromMap/toMap and fromJson/toJson serialization
├── services/    # Firebase Auth, Cloud Firestore, and SharedPreferences service implementations
├── data/        # Provider ChangeNotifier stores & reactive session/trip state management
├── features/    # Domain screens (trips, discover, groups, expenses)
└── ui/          # Shared theme, assets, AsyncStateView (loading/empty/error+retry), and SnackBar helpers
```

Screens never call Firebase or SharedPreferences directly; all backend operations are isolated in `lib/services/` and surfaced reactively through `lib/data/` providers.

## Local Persistence

| What | Where on the device | Kept until |
|---|---|---|
| Trips, groups, expenses, places and other records | Cloud Firestore's on-device database (offline persistence, enabled in `lib/main.dart`) | Updated with every create, edit and delete |
| Theme, language, notifications, default currency | SharedPreferences (`pref_*`) | Changed by the user |
| Last open tab | SharedPreferences (`state_last_tab`) | Another tab is opened; login and logout go back to Trips |
| Unfinished New Trip form | SharedPreferences (`draft_new_trip_<uid>`), one per user | The trip is created, **Start over** is tapped or the user logs out |
| Time the notification list was last opened | SharedPreferences (`notifications_last_seen`) | The list is opened again |
| Last weather answer of each city stop and last rate of each currency pair | SharedPreferences (`cache_*`) | A newer answer arrives or the user logs out |

Missing, empty or broken saved values fall back to defaults or an empty form. Passwords and private keys are never written by the app; Firebase Authentication manages the sign-in session.

## Caching and Offline Support

- **Reading offline:** trips, groups, expenses and places that were loaded before stay visible from Firestore's on-device cache. Weather and exchange rates fall back to the last saved answer, shown with the time it was received.
- **Outdated data:** a banner above every screen tells the user they are offline and since when the data is shown.
- **Writing offline:** creates, edits and deletes change the cache right away and are sent when the connection is back (`lib/services/firestore_offline.dart`). Actions that need the server, such as creating, joining or deleting a group and deleting a trip, stop with a message instead of loading forever.
- **Refreshing:** live lists update by themselves when the connection returns; nearby places that failed and outdated weather are loaded again.
- **Logging out** removes the cached records from the device, so the next user cannot see them. If some changes were not sent yet, the app asks first.

## Getting Started

### Prerequisites

- **Flutter SDK:** developed and tested with Flutter `3.50.1` (Dart `3.14.0`); any Flutter `>=3.50.0` works — see the [Flutter install guide](https://docs.flutter.dev/install).
- An Android emulator, iOS simulator, or physical device.

Firebase client configuration files (`lib/firebase_options.dart`, `android/app/google-services.json`, and `ios/Runner/GoogleService-Info.plist`) for project `tripmate-310` are included in the repository so the app runs out of the box after cloning.

### Data Source Setup

No extra setup is needed to run the app against the team's Firebase project.

- **Firebase Authentication & Cloud Firestore** use project `tripmate-310`, and the security rules are in `firestore.rules`. To run against your own Firebase project instead, run `flutterfire configure`, enable the Email/Password sign-in method, create a Cloud Firestore database, and deploy the rules with `firebase deploy --only firestore:rules`.
- **Sign-up** accepts any valid email address and requires email verification before the app opens. A verified test account for grading is given in the Step 3 PDF on SUCourse; it is not stored in this repository.
- **REST APIs** (Open-Meteo for weather, Frankfurter for exchange rates, and Nominatim for geocoding) are public and need no API keys.
- **SharedPreferences** needs no setup; see [Local Persistence](#local-persistence) for what it keeps.

### Run Locally

```bash
git clone https://github.com/adasarabil/TripMate.git
cd TripMate
flutter pub get
flutter devices
flutter run -d <device-id>
```

### iOS build warnings

After switching from `flutter run` to Xcode, you may see `Stale file` warnings for files under `build/ios/Debug-iphoneos`. Flutter and Xcode use different output directories. Open `ios/Runner.xcworkspace`, select **Runner**, then choose **Product → Clean Build Folder** and **Product → Build**. This refreshes Xcode’s build records without changing the app or its dependencies.

### Verify Static Analysis & Tests

```bash
flutter analyze
flutter test
```

## Course Information

- **Course:** CS310 Mobile Application Development, Sabancı University
- **Term:** Fall 2026

### Trip cover photos

The bundled [Rome](https://images.unsplash.com/photo-1552832230-c0197dd311b5) and [airplane wing](https://images.unsplash.com/photo-1436491865332-7a61a109cc05) photos are from [Unsplash](https://unsplash.com/license). They provide offline covers when a trip has no custom photo.
