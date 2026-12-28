# Step 5: bugs already fixed during 5.2

Ada fixed these three bugs while working on 5.2 (Caching and Offline Support). They may also count towards the "at least 5 bugs" of 5.4 (Bug Fixing).

**Status: not decided yet.** No GitHub Issues have been opened for them. **Ask Ada before adding them to the 5.4 list, opening Issues for them or putting them in the PDF**; whoever does 5.4 decides together with Ada whether to use them. The spec does not say whether one fix may count for both 5.2 and 5.4, so finding five other bugs as well is safer.

## 1. Saving while offline never finished

- **Problem:** without a connection, saving an expense, activity, place log, poll, checklist item or trip change kept the button loading forever.
- **Cause:** the app waited for Firestore's server confirmation, which does not come while offline.
- **Fix:** a save waits at most 3 seconds, then stays queued and is sent when the connection is back. Creating, joining or deleting a group, changing its members and deleting a trip need the server, so they stop with a clear message.
- **Commit:** [4dbbe3f](https://github.com/adasarabil/TripMate/commit/4dbbe3ffed0f2ccde44a038656640fd081407047)
- **Test:** `test/services/firestore_offline_test.dart`

## 2. Nearby places looked empty while offline

- **Problem:** opening a city offline for the first time showed no places instead of a connection error, and it stayed empty after reconnecting.
- **Cause:** an empty answer from the local cache was treated as the real list.
- **Fix:** it is now shown as an error, and the city loads again when the connection is back.
- **Commit:** [dfcade7](https://github.com/adasarabil/TripMate/commit/dfcade78c40de9dddb9729fcb7ee3fe1225f19d6)
- **Test:** `test/discover/places_store_test.dart` (covers loading again after an error)

## 3. Records stayed on the device after logout

- **Problem:** the previous user's cached records were still stored on the device after logging out.
- **Cause:** logout cleared the app's memory but not Firestore's on-device cache.
- **Fix:** logout deletes the cache. If some changes were not sent yet, the app asks first.
- **Commit:** [ccb3f84](https://github.com/adasarabil/TripMate/commit/ccb3f849e481cf11fea8002bd9a5c1a91a45f16b)
- **Test:** `test/connection/logout_cache_test.dart` (uses a fake cache)

## Checked on an Android emulator

Tried on 28 December 2026 in airplane mode, with local test servers and two test accounts instead of the real Firebase project:

- An expense saved offline closed the form and reached the server after reconnecting.
- Joining a group offline stopped with a message.
- After logout, the first account's trip, expense and weather were gone from the app's files on the device, and the second account saw none of them.

Bug 2 is only covered by the automated test. A real phone has not been tried.
