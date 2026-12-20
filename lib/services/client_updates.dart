import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:shorebird_code_push/shorebird_code_push.dart';

class ClientUpdates extends ChangeNotifier with WidgetsBindingObserver {
  ClientUpdates(this._updater);

  static final instance = ClientUpdates(ShorebirdUpdater());
  final ShorebirdUpdater _updater;
  bool _wasInBackground = false;
  bool _started = false;
  bool _disposed = false;
  bool busy = false;
  bool failed = false;
  int? current;
  int? next;

  bool get available => _updater.isAvailable;
  bool get restartRequired =>
      current != null && next != null && current != next;
  String get status {
    if (restartRequired) {
      return next == 0
          ? 'Restart to restore the original version'
          : 'Patch $next ready to apply';
    }
    if (busy) return 'Checking for updates…';
    if (failed) return 'Update check failed. Refresh Home to retry.';
    if (current == null) return 'Reading patch status…';
    return current == 0 ? 'Original release' : 'Patch $current active';
  }

  void start() {
    if (_started || !available) return;
    _started = true;
    WidgetsBinding.instance.addObserver(this);
    // The engine already checks on cold start. Only read local state here.
    unawaited(check(localOnly: true));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Ignore the initial resume and temporary interruptions while visible.
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      _wasInBackground = true;
    } else if (state == AppLifecycleState.resumed && _wasInBackground) {
      _wasInBackground = false;
      unawaited(check());
    }
  }

  Future<void> check({bool localOnly = false}) async {
    if (_disposed || busy || !available) return;
    busy = true;
    if (!localOnly) {
      failed = false;
      notifyListeners();
    }
    try {
      if (!localOnly) {
        final result = await _updater.checkForUpdate();
        if (result == UpdateStatus.outdated) await _updater.update();
        if (result == UpdateStatus.unavailable) failed = true;
      }
      final active = await _updater.readCurrentPatch();
      final pending = await _updater.readNextPatch();
      current = active?.number ?? 0;
      next = pending?.number ?? 0;
    } catch (_) {
      // A patch service outage must not interrupt bookings or session state.
      failed = true;
    } finally {
      busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    if (_started) WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}
