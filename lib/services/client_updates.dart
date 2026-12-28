import 'package:pwa/view_models/home.vm.dart' show HomeViewModel;
import 'package:pwa/services/booking_diagnostics.dart';
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:shorebird_code_push/shorebird_code_push.dart';

class ClientUpdates extends ChangeNotifier with WidgetsBindingObserver {
  ClientUpdates(this._updater, {this.restart, this.canRestart});

  final Future<bool> Function(int)? restart;
  final Future<bool> Function()? canRestart;
  bool _restarting = false;
  bool _visible = false;
  static const _channel = MethodChannel('com.ppctoda.customer/ota');

  static final instance = ClientUpdates(ShorebirdUpdater(),
      canRestart: HomeViewModel.safeToRestart,
      restart: !kIsWeb && defaultTargetPlatform == TargetPlatform.android
          ? (patch) async =>
              await _channel.invokeMethod<bool>('restart', patch) ?? false
          : null);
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
    _visible =
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    unawaited(check());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _visible = state == AppLifecycleState.resumed;
    if (_visible && restart != null && restartRequired && next! > 0) {
      _wasInBackground = false;
      unawaited(_restartIfReady());
      return;
    }
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      _wasInBackground = true;
    } else if (state == AppLifecycleState.resumed && _wasInBackground) {
      _wasInBackground = false;
      unawaited(check());
    }
  }

  Future<void> _restartIfReady() async {
    if (_disposed ||
        !_visible ||
        _restarting ||
        restart == null ||
        !restartRequired ||
        next! <= 0) {
      return;
    }
    _restarting = true;
    try {
      final guard = canRestart;
      if (guard != null && (!await guard() || _disposed || !_visible)) {
        _restarting = false;
        return;
      }
      bookingProbe((p) => p.emit(TracePoint.restartRequested));
      _restarting = await restart!(next!);
    } catch (error) {
      _restarting = false;
      debugPrint('ClientOTA restart deferred: $error');
    }
  }

  Future<void> check({bool localOnly = false}) async {
    if (_disposed || busy || _restarting || !available) return;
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
      bookingProbe((p) {
        p.patch = current;
        p.emit(TracePoint.patchRead, flag: restartRequired);
      });
      debugPrint('ClientOTA active=$current next=$next foreground=$_visible');
      if (!localOnly) await _restartIfReady();
    } catch (_) {
      bookingProbe((p) => p.emit(TracePoint.patchCheckFailed));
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
