import 'dart:async';

import 'package:flutter/foundation.dart';

import '../services/connection_service.dart';

enum ConnectionStatus {
  /// Talking to the server normally.
  online,

  /// No connection: data comes from the cache and writes are queued.
  offline,

  /// Back online and sending the writes made while offline.
  syncing,
}

/// Holds the connection state for the signed-in user.
///
/// A short cache-only moment is normal while the app starts, so the store
/// waits [offlineDelay] before it reports [ConnectionStatus.offline].
class ConnectionStore extends ChangeNotifier {
  ConnectionStore({
    required this._service,
    this.offlineDelay = const Duration(seconds: 3),
    this._now = DateTime.now,
  });

  final ConnectionService _service;
  final Duration offlineDelay;
  final DateTime Function() _now;

  ConnectionStatus _status = ConnectionStatus.online;
  StreamSubscription<bool>? _subscription;
  Timer? _offlineTimer;
  String? _boundUid;
  int _syncRun = 0;
  bool _serverSeen = false;
  DateTime? _lastOnlineAt;

  ConnectionStatus get status => _status;
  bool get isOffline => _status == ConnectionStatus.offline;
  bool get isSyncing => _status == ConnectionStatus.syncing;

  /// When the server was last reached, or null while online and when it has
  /// not been reached since the app started.
  DateTime? get lastOnlineAt => _lastOnlineAt;

  /// Starts watching the connection for [uid]. Calling it again with the
  /// same user does nothing.
  void bindUser(String uid) {
    if (uid == _boundUid) return;
    _stop();
    _boundUid = uid;
    _subscription = _service.watchOnline(uid).listen(
          _onOnlineChanged,
          // A listener error (for example a rules rejection) says nothing
          // about the network, so it does not change the status.
          onError: (Object _) {},
        );
  }

  /// Whether changes made on this device have not reached the server within
  /// [wait]. Logging out would lose them.
  Future<bool> hasUnsentChanges({
    Duration wait = const Duration(seconds: 2),
  }) async {
    try {
      await _service.waitForPendingWrites().timeout(wait);
      return false;
    } catch (_) {
      return true;
    }
  }

  /// Stops watching, for example after sign-out.
  void clear() {
    _stop();
    _setStatus(ConnectionStatus.online);
  }

  void _onOnlineChanged(bool online) {
    if (!online) {
      if (_serverSeen) _lastOnlineAt ??= _now();
      if (_status == ConnectionStatus.offline || _offlineTimer != null) return;
      _syncRun++;
      _offlineTimer = Timer(offlineDelay, () {
        _offlineTimer = null;
        _setStatus(ConnectionStatus.offline);
      });
      return;
    }

    _serverSeen = true;
    _lastOnlineAt = null;
    _offlineTimer?.cancel();
    _offlineTimer = null;
    if (_status == ConnectionStatus.offline) {
      _syncPendingWrites();
    }
  }

  Future<void> _syncPendingWrites() async {
    final run = ++_syncRun;
    _setStatus(ConnectionStatus.syncing);
    try {
      await _service.waitForPendingWrites();
    } catch (_) {
      // Failed writes are reported by the screen that made them.
    }
    // The connection may have dropped again while we waited.
    if (run == _syncRun && _status == ConnectionStatus.syncing) {
      _setStatus(ConnectionStatus.online);
    }
  }

  void _stop() {
    _subscription?.cancel();
    _subscription = null;
    _offlineTimer?.cancel();
    _offlineTimer = null;
    _boundUid = null;
    _serverSeen = false;
    _lastOnlineAt = null;
    _syncRun++;
  }

  void _setStatus(ConnectionStatus next) {
    if (next == _status) return;
    _status = next;
    notifyListeners();
  }

  @override
  void dispose() {
    _stop();
    super.dispose();
  }
}
