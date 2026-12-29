part of 'booking_diagnostics.dart';

// Off unless explicitly enabled after the matching Firestore rules are live.
// Only read app values inside the guarded callback. Never return app decisions.
const bookingProbeEnabled = bool.fromEnvironment('BOOKING_DIAGNOSTICS_V2');
void bookingProbe(void Function(BookingProbe) observe) {
  if (!bookingProbeEnabled) return;
  try {
    final probe = BookingProbe.live;
    if (probe.authenticate()) observe(probe);
  } catch (_) {}
}

enum TracePoint {
  acceptFromAssignment,
  acceptFromCard,
  acceptFromPending,
  acceptSkipped,
  acceptStart,
  actionRejectedClose,
  activeClearedOnError,
  assignmentChanged,
  assignmentDeleteRequested,
  assignmentDeleteReturned,
  assignmentDifference,
  assignmentOverlap,
  assignmentWithoutCard,
  authRejected,
  availabilityConfirmed,
  availabilityFailed,
  availabilityRequested,
  bookTapped,
  cancelChanged,
  cancelChat,
  cancelNoCard,
  cancelReply,
  cancelReplySent,
  cancelSignal,
  cancelStart,
  cardAbsent,
  cardBuilt,
  cardOffstage,
  cardRestored,
  chatNoCard,
  chatReceived,
  connectionBanner,
  currentRequest,
  driverFound,
  fareDifference,
  finishStart,
  homeDisposed,
  homeMounted,
  invalidOrder,
  lateResult,
  lifecycle,
  listenerEmpty,
  listenerRequested,
  listenerStarted,
  listenersStopped,
  loadingStuck,
  locationCheck,
  locationReady,
  locationUnavailable,
  logout,
  markupDifference,
  nativeSoundFailed,
  nativeSoundRequested,
  nativeSoundReturned,
  nativeSoundStopped,
  nativeStopFailed,
  noActiveBooking,
  noMatchingDriver,
  orderReplaced,
  overlappingSubmit,
  passStart,
  patchCheckFailed,
  patchRead,
  paymentDifference,
  paymentSelected,
  pendingRoute,
  pendingTooLong,
  permissionChecked,
  playerSample,
  pushBackground,
  pushDuplicate,
  pushForeground,
  pushLaunch,
  pushOpened,
  quickChat,
  rebookFromChat,
  rebookSearch,
  rebookStart,
  rebookTapped,
  receiptRestored,
  refreshDequeued,
  refreshQueued,
  refreshStuck,
  refreshWaitingForHome,
  repeatedAccept,
  requestFailed,
  requestResult,
  requestTimeout,
  restartRequested,
  restoredBanner,
  searchStart,
  serverBanner,
  signalRefresh,
  soundFailed,
  soundPlayCalled,
  soundPlaybackReturned,
  soundRequested,
  soundRetryPlanned,
  soundStopFailed,
  soundStopRequested,
  soundStopped,
  soundWithoutCard,
  spotOverlap,
  spotSignal,
  spotStart,
  spotTapped,
  statusDifference,
  statusRegression,
  statusResolved,
  submitStart,
  submitStuck,
  submittedOrder,
  tokenFailed,
  tokenRefreshed,
  transportFailure,
  unexpectedOrder,
  updateStart,
  walletChecked,
  walletFailed,
  weakConnectionBanner,
  workerFailed,
  workerRegistered
}

class BookingProbe {
  BookingProbe(this.sink);
  static final live = BookingProbe(BookingDiagnostics.instance);
  final BookingDiagnostics sink;
  int? _actor, _card, _expected, _lastAccepted, _lastSubmitted, _lastApi;
  int _seq = 0, _pending = 0, _writes = 0, _dropped = 0, _failed = 0;
  int? patch;
  bool _foreground = true;
  DateTime? _resumedAt;
  int? _covered;

  int retryStarted({required bool? manual}) {
    final n = ++_operation;
    emit(TracePoint.refreshDequeued, id: _active, request: n, flag: manual, critical: true);
    return n;
  }

  void retryFinished(int? n, bool verified) {
    if (n != null) {
      emit(TracePoint.signalRefresh, request: n, flag: verified, critical: true);
    }
  }
  String _session = '';
  DateTime? _window, _acceptedAt;
  final _recent = <TracePoint, (String, DateTime)>{};
  final _codes = <int, String>{};
  final _alarms = <TracePoint, Timer>{};
  final _operations = <int, (DateTime, TracePoint)>{};
  final _notifications = <String>{};
  int _operation = 0;
  int? _active, _pendingOrder, _refreshTrace, _lost;
  String? _lastStatus;
  int? _soundId, _currentTrace;
  bool _loadingReported = false;
  int? _loadingId;
  // Skip redundant observer work without bypassing authentication on writes.
  bool needsLoadingCheck(bool loading, int? id, int? actor) {
    if (_actor != actor) return true;
    final armed = _alarms.containsKey(TracePoint.loadingStuck);
    if (!loading) return armed || _loadingReported;
    return id != _loadingId || (_foreground && !armed && !_loadingReported);
  }

  bool needsCardFrame(int? id, bool? current, int? actor) {
    if (_actor != actor || id != _card || !_foreground) return true;
    if (id == null) return false;
    if (current == false) return _covered != id;
    return current == true && (_covered == id || _resumedAt != null);
  }

  void loading(bool loading, int? id) {
    if (!loading || id != _loadingId) {
      _loadingId = id;
      _loadingReported = false;
      _alarms.remove(TracePoint.loadingStuck)?.cancel();
    }
    if (!loading || _loadingReported) return;
    if (!_alarms.containsKey(TracePoint.loadingStuck) && _foreground) {
      _watch(TracePoint.loadingStuck, 15, id);
    }
  }

  void disposeHome() {
    _resumedAt = null;
    _covered = null;
    emit(TracePoint.homeDisposed);
    _loadingReported = false;
    _card = null;
    for (final t in _alarms.values) {
      t.cancel();
    }
    _alarms.clear();
  }

  // Correlate existing refresh traces without modifying their request lifecycle.
  void observe(
      BookingEvent event, Order? order, BookingReason? reason, int? request) {
    final id = order?.id;
    if (event == BookingEvent.refreshRequested) _refreshTrace = request;
    if (event == BookingEvent.refreshSkipped) _refreshTrace = null;
    if (event == BookingEvent.refreshFailed &&
        request != null &&
        request == _currentTrace &&
        _lastApi != null) {
      finish(_lastApi, id: id, error: const FormatException());
    }
    if (event == BookingEvent.bookingRemoved && id != null) {
      if (reason == BookingReason.refreshError &&
          const {'pending', 'preparing', 'ready', 'enroute', 'ongoing'}
              .contains(order?.status)) {
        emit(TracePoint.activeClearedOnError, order: order, critical: true);
        _lost = id;
      } else if (_expected == id) {
        _expected = null;
        _alarms.remove(TracePoint.assignmentWithoutCard)?.cancel();
        _alarms.remove(TracePoint.soundWithoutCard)?.cancel();
      }
      _alarms.remove(TracePoint.pendingTooLong)?.cancel();
      _pendingOrder = null;
    }
    if (event != BookingEvent.bookingReceived &&
        event != BookingEvent.bookingDisplayed) {
      return;
    }
    if (id == null) return;
    if (_active != null && _active != id) {
      emit(TracePoint.orderReplaced, order: order);
    }
    if (id == _active && order?.status != _lastStatus) {
      const ranks = {
        'pending': 1,
        'preparing': 2,
        'ready': 3,
        'enroute': 4,
        'delivered': 5
      };
      if ((ranks[_lastStatus] ?? 0) > (ranks[order?.status] ?? 100)) {
        emit(TracePoint.statusRegression,
            order: order, signal: _lastStatus, critical: true);
      }
    }
    _active = id;
    _lastStatus = order?.status;
    if (order?.status == 'pending') {
      if (_pendingOrder != id) _watch(TracePoint.pendingTooLong, 30, id);
      _pendingOrder = id;
    } else {
      _pendingOrder = null;
      _alarms.remove(TracePoint.pendingTooLong)?.cancel();
    }
    if (_card != id &&
        _expected == null &&
        const {'pending', 'preparing', 'ready', 'enroute'}
            .contains(order?.status)) {
      expectBooking(id);
    }
  }

  bool authenticate() {
    final user = sink.identity();
    if (user != _actor) {
      for (final t in _alarms.values) {
        t.cancel();
      }
      _alarms.clear();
      _operations.clear();
      _resumedAt = null;
      _covered = null;
      _loadingReported = false;
      _notifications.clear();
      _recent.clear();
      _codes.clear();
      _actor = null;
      _active = _pendingOrder = _lost = _refreshTrace = _soundId = null;
      _lastStatus = null;
      _card = _expected = _lastAccepted = _lastSubmitted = _lastApi = null;
      _acceptedAt = _window = null;
      _seq = _writes = _dropped = _failed = 0;
      if (user == null) return false;
      final rng = Random.secure();
      _session = List.generate(
              4, (_) => rng.nextInt(1 << 30).toRadixString(16).padLeft(8, '0'))
          .join();
      _actor = user;
    }
    return user != null;
  }

  void emit(TracePoint event,
      {Order? order,
      int? id,
      String? code,
      int? target,
      int? request,
      int? http,
      String? signal,
      bool? flag,
      int? elapsed,
      bool critical = false}) {
    if (_actor == null) return;
    final now = sink.clock().toUtc();
    final booking = id ??
        order?.id ??
        (const {
          TracePoint.soundPlayCalled,
          TracePoint.soundFailed,
          TracePoint.nativeSoundFailed,
          TracePoint.nativeSoundReturned,
          TracePoint.soundStopRequested,
          TracePoint.soundStopped,
          TracePoint.nativeSoundStopped
        }.contains(event)
            ? _soundId
            : null);
    final candidate = code ?? order?.code;
    if (booking != null &&
        booking > 0 &&
        candidate != null &&
        _codes[booking] != candidate &&
        BookingDiagnostics._safeCode.hasMatch(candidate) &&
        (order == null || order.id == booking && order.code == candidate)) {
      _codes[booking] = candidate;
      if (_codes.length > 12) _codes.remove(_codes.keys.first);
    }
    final known = _codes[booking];
    final status = BookingDiagnostics._status(order?.status);
    final remote = BookingDiagnostics._status(signal);
    final key = '$booking/$status/$remote/$target/$http/$flag/$request';
    final prior = _recent[event];
    // Repeated stop calls while idle should not crowd out recovery evidence.
    if ((event == TracePoint.nativeSoundStopped || event == TracePoint.cancelNoCard) &&
        prior?.$1 == key && now.difference(prior!.$2).inSeconds < 5) { return; }
    if ((event == TracePoint.spotSignal || event == TracePoint.walletChecked ||
            event == TracePoint.patchRead) &&
        prior?.$1 == key &&
        now.difference(prior!.$2).inSeconds < 30) {
      return;
    }
    if (!critical &&
        prior != null &&
        prior.$1 == key &&
        now.difference(prior.$2).inMilliseconds < 750) {
      return;
    }
    if (_window == null ||
        now.isBefore(_window!) ||
        now.difference(_window!).inMinutes >= 1) {
      _window = now;
      _writes = 0;
    }
    // Independent of the original telemetry budget. Reserve space for incidents.
    // Leave the last four critical slots for actual incidents and push
    // delivery, even when routine critical events repeatedly fill the budget.
    final incident = critical && const {
      TracePoint.pushForeground, TracePoint.pushBackground,
      TracePoint.chatNoCard, TracePoint.cancelNoCard,
      TracePoint.actionRejectedClose,
      TracePoint.nativeSoundFailed, TracePoint.soundFailed,
      TracePoint.soundWithoutCard, TracePoint.assignmentWithoutCard,
      TracePoint.activeClearedOnError, TracePoint.refreshStuck,
      TracePoint.submitStuck, TracePoint.requestTimeout,
      TracePoint.statusRegression, TracePoint.repeatedAccept,
    }.contains(event);
    if (_writes >= (incident ? 36 : critical ? 32 : 26) ||
        _pending >= (incident ? 8 : critical ? 7 : 6)) {
      _dropped++;
      return;
    }
    _recent[event] = (key, now);
    final data = <String, dynamic>{
      'schema': 2,
      'app': 'client',
      'platform': kIsWeb ? 'web' : defaultTargetPlatform.name,
      'build': int.tryParse(versionCode ?? '') ?? 0,
      'session': _session,
      'seq': ++_seq,
      'user_id': _actor,
      'event': event.name,
      'critical': critical,
      'at': FieldValue.serverTimestamp(),
      'device_at': Timestamp.fromDate(now),
      'bookingDiagnosticExpireAt':
          Timestamp.fromDate(now.add(const Duration(days: 10))),
      if (patch != null) 'patch': patch,
      if (event == TracePoint.currentRequest && _refreshTrace != null)
        'refresh_trace': _refreshTrace,
      if (booking != null && booking > 0) 'booking_id': booking,
      if (_expected != null) 'expected_id': _expected,
      if (_card != null) 'card_id': _card,
      if (order?.driverId != null) 'driver_id': order?.driverId,
      if (target != null) 'target_id': target,
      if (status != null) 'status': status,
      if (remote != null) 'signal': remote,
      if (flag != null) 'flag': flag,
      if (request != null) 'request': request,
      if (http != null) 'http': http,
      if (elapsed != null) 'duration_ms': elapsed.clamp(0, 86400000),
      if (_dropped != 0) 'dropped': _dropped,
      if (_failed != 0) 'write_failures': _failed,
    };
    _writes++;
    _pending++;
    unawaited(_send(
        known == null ? 'booking_diagnostics' : 'orders/$known/diagnostics',
        data));
  }

  Future<void> _send(String path, Map<String, dynamic> data) async {
    try {
      await sink.write(path, data);
    } catch (_) {
      if (data['session'] == _session) _failed++;
    } finally {
      _pending--;
    }
  }

  void _watch(TracePoint point, int seconds, int? id, {int? request}) {
    _alarms.remove(point)?.cancel();
    final session = _session;
    _alarms[point] = Timer(Duration(seconds: seconds), () {
      try {
        _alarms.remove(point);
        if (!authenticate() || session != _session || !_foreground) return;
        if (request != null && !_operations.containsKey(request)) return;
        if (point == TracePoint.assignmentWithoutCard ||
            point == TracePoint.soundWithoutCard) {
          if (_card != null && (id == null || id == _card)) return;
        }
        if (point == TracePoint.loadingStuck) _loadingReported = true;
        emit(point, id: id, request: request, critical: true);
      } catch (_) {}
    });
  }

  void lifecycle(AppLifecycleState state) {
    final wasForeground = _foreground;
    _foreground = state == AppLifecycleState.resumed;
    if (!wasForeground && _foreground) _resumedAt = sink.clock();
    if (!_foreground) _resumedAt = null;
    if (!_foreground) {
      _pendingOrder = null;
      for (final timer in _alarms.values) {
        timer.cancel();
      }
      _alarms.clear();
    }
    emit(TracePoint.lifecycle, flag: _foreground);
  }

  void expectBooking(int? id, {bool sound = false}) {
    if (id != null && id > 0) {
      if (_expected != null && _expected != id) {
        _alarms.remove(TracePoint.soundWithoutCard)?.cancel();
        _alarms.remove(TracePoint.assignmentWithoutCard)?.cancel();
      }
      _expected = id;
    }
    if (_card != null && (id == null || _card == id)) {
      _expected = null;
      return;
    }
    if (_foreground) {
      _watch(
          sound
              ? TracePoint.soundWithoutCard
              : TracePoint.assignmentWithoutCard,
          5,
          id);
    }
  }

  void card(Order? order, {bool? routeCurrent}) {
    final id = order?.id;
    if (!_foreground) {
      emit(TracePoint.cardOffstage, order: order);
      return;
    }
    if (id != null && routeCurrent == false && _covered != id) {
      _covered = id;
      emit(TracePoint.cardOffstage, order: order, flag: false);
    }
    if (routeCurrent == true && id != null) {
      final resumed = _resumedAt;
      if (resumed != null || _covered == id) {
        final elapsed = resumed == null ? null : sink.clock().difference(resumed);
        if (elapsed == null || elapsed.inSeconds < 120) {
          emit(TracePoint.cardRestored, order: order, flag: true,
              elapsed: elapsed?.inMilliseconds, critical: true);
        }
      }
      _resumedAt = null;
      _covered = null;
    }
    if (id == null) {
      _covered = null;
      _resumedAt = null;
    }
    if (_card == id) return;
    if (id != null && id == _lost) {
      emit(TracePoint.cardRestored, order: order, critical: true);
      _lost = null;
    }
    _card = id;
    if (id != null && (_expected == null || _expected == id)) {
      _alarms.remove(TracePoint.soundWithoutCard)?.cancel();
      _alarms.remove(TracePoint.assignmentWithoutCard)?.cancel();
    }
    emit(id == null ? TracePoint.cardAbsent : TracePoint.cardBuilt,
        order: order, id: id ?? _active);
    if (_expected == id) _expected = null;
  }

  // A background isolate may have no patch metadata on the first push.
  // Never hold up notification handling while reading it.
  Future<void> observeBackgroundPatch(
      int trace, Future<int?> Function() read) async {
    if (patch != null || _actor == null) return;
    final session = _session;
    try {
      final value = await read();
      if (value == null || value <= 0 || !authenticate() || session != _session) {
        return;
      }
      patch = value;
      emit(TracePoint.patchRead, request: trace);
    } catch (_) {
      // An unavailable updater must not interrupt the notification handler.
    }
  }

  int notification(TracePoint point, dynamic message, {bool? pending}) {
    final trace = ++_operation;
    final data = message.data;
    final chat = BookingChatHint.parse(data);
    final id = chat?.knownId(_codes) ??
        int.tryParse('${data["order_id"] ?? data["booking_id"]}');
    final String? key = message.messageId;
    final DateTime? sent = message.sentTime;
    final age = sent == null || sent.millisecondsSinceEpoch <= 0
        ? null : sink.clock().difference(sent).inMilliseconds;
    if (key != null &&
        point != TracePoint.pushOpened &&
        point != TracePoint.pushLaunch) {
      if (!_notifications.add(key)) emit(TracePoint.pushDuplicate, id: id);
      if (_notifications.length > 16) {
        _notifications.remove(_notifications.first);
      }
    }
    emit(point,
        id: id,
        request: trace,
        flag: pending,
        critical: pending == true,
        elapsed: age == null || age < 0 || age >= 86400000 ? null : age);
    if (chat != null || '${data["is_chat"]}' == '1') {
      // A background handler has no knowledge of the visible widget tree.
      final foreground = point == TracePoint.pushForeground && _foreground;
      final missing = foreground && _card == null;
      emit(missing ? TracePoint.chatNoCard : TracePoint.chatReceived,
          id: id, request: trace, flag: foreground, critical: missing);
    }
    return trace;
  }

  // One bounded sample. A player state cannot prove speaker audibility.
  void playbackSample(bool Function() playing) {
    const point = TracePoint.playerSample;
    final session = _session;
    final id = _soundId;
    _alarms.remove(point)?.cancel();
    _alarms[point] = Timer(const Duration(milliseconds: 500), () {
      try {
        _alarms.remove(point);
        if (!authenticate() || session != _session || !_foreground) return;
        emit(point, id: id, flag: playing());
      } catch (_) {}
    });
  }

  void sound(Map data, bool background) {
    final id = int.tryParse('${data["order_id"] ?? data["booking_id"]}');
    _soundId = id;
    emit(
        background
            ? TracePoint.nativeSoundRequested
            : TracePoint.soundRequested,
        id: id);
    if (!background) expectBooking(id, sound: true);
  }

  int start(TracePoint point, {int? id, int? target, String? signal}) {
    final n = ++_operation;
    final now = sink.clock();
    if (_operations.length >= 16) _operations.remove(_operations.keys.first);
    _operations[n] = (now, point);
    if (point == TracePoint.currentRequest) {
      _lastApi = n;
      _currentTrace = _refreshTrace;
      // Fire after the 15-second deadline so an ordinary timeout is not
      // double counted as a hung refresh.
      _watch(TracePoint.refreshStuck, 18, id, request: n);
    }
    if (point == TracePoint.submitStart || point == TracePoint.spotStart) {
      if (_lastSubmitted != null && _operations.containsKey(_lastSubmitted)) {
        emit(TracePoint.overlappingSubmit, request: n, critical: true);
      }
      _lastSubmitted = n;
      _watch(TracePoint.submitStuck, 15, id, request: n);
    }
    if (point == TracePoint.acceptStart && id != null) {
      if (_lastAccepted == id &&
          _acceptedAt != null &&
          now.difference(_acceptedAt!).inSeconds < 10) {
        emit(TracePoint.repeatedAccept, id: id, request: n, critical: true);
      }
      _lastAccepted = id;
      _acceptedAt = now;
    }
    emit(point,
        id: id,
        target: target,
        signal: signal,
        request: n,
        critical:
            point == TracePoint.submitStart || point == TracePoint.spotStart);
    if (point == TracePoint.currentRequest) _refreshTrace = null;
    return n;
  }

  void finish(int? n, {int? id, int? http, Object? body, Object? error, String? localFailure}) {
    final op = _operations.remove(n);
    if (op == null) return;
    if (n == _lastApi) _alarms.remove(TracePoint.refreshStuck)?.cancel();
    if (n == _lastSubmitted) _alarms.remove(TracePoint.submitStuck)?.cancel();
    final elapsed = sink.clock().difference(op.$1).inMilliseconds;
    final order = body is Map ? body['order'] : null;
    final found = order is Map ? int.tryParse('${order["id"]}') : null;
    final code = order is Map && order['code'] is String
        ? order['code'] as String
        : null;
    final current = op.$2 == TracePoint.currentRequest;
    final empty = current &&
        body is Map &&
        body.containsKey('order') &&
        order == null &&
        (http == 200 || http == 500 && body.length == 1);
    if (http != null &&
        http >= 200 &&
        http < 300 &&
        found != null &&
        (op.$2 == TracePoint.submitStart || op.$2 == TracePoint.spotStart)) {
      expectBooking(found);
    }
    final localTimeout = const {'deadline', 'connectionTimeout', 'sendTimeout',
        'receiveTimeout'}.contains(localFailure);
    final point = localTimeout
        ? TracePoint.requestTimeout
        : localFailure != null
            ? TracePoint.transportFailure
            : empty
        ? TracePoint.noActiveBooking
        : http == 401 || http == 403
            ? TracePoint.authRejected
            : http == 408 || error is TimeoutException
                ? TracePoint.requestTimeout
                : http == 0
                    ? TracePoint.transportFailure
                    : error != null || http == null || http >= 400
                        ? TracePoint.requestFailed
                        : current && found == null
                            ? TracePoint.invalidOrder
                            : TracePoint.requestResult;
    emit(point,
        id: found ?? id,
        code: code,
        // Synthetic status values belong to the UI, never attribute them to HTTP.
        http: localFailure == null ? http : null,
        flag: localFailure == null ? null :
            (localTimeout ? localFailure == 'deadline' : localFailure == 'cancel'),
        elapsed: elapsed,
        request: n,
        critical: op.$2 == TracePoint.submitStart ||
            op.$2 == TracePoint.spotStart ||
            (point != TracePoint.requestResult && !empty));
    if (current && n != _lastApi) {
      emit(TracePoint.lateResult, id: found, request: n, critical: true);
    }
    if (current && found != null && _expected != null && found != _expected) {
      emit(TracePoint.unexpectedOrder, id: found, request: n, critical: true);
    }
  }

  void snapshot(Order? order, Map? data) {
    if (order == null || data == null) return;
    final signal = data['status'];
    if (signal is String && signal != order.status) {
      emit(TracePoint.statusDifference, order: order, signal: signal);
    }
    final target = int.tryParse('${data["driver_id"]}');
    if (target != null && target != order.driverId) {
      emit(TracePoint.assignmentDifference, order: order, target: target);
    }
    final cancel = data['cancel_request_status'];
    if (cancel is String && cancel.isNotEmpty && cancel != 'null') {
      emit(_card == null ? TracePoint.cancelNoCard : TracePoint.cancelSignal,
          order: order, signal: cancel, critical: _foreground && _card == null);
    }
    for (final pair in {
      'total': (order.total, TracePoint.fareDifference),
      'markup_amount': (order.markupAmount, TracePoint.markupDifference),
      'payment_method_id': (order.paymentMethodId, TracePoint.paymentDifference)
    }.entries) {
      final value = num.tryParse('${data[pair.key]}');
      if (value != null &&
          pair.value.$1 != null &&
          (value - pair.value.$1!).abs() >= 0.005) {
        emit(pair.value.$2, order: order);
      }
    }
  }
}

// The spread contributes no widgets. Only observe the branch after a frame.
List<Widget> traceBookingCard(
    BuildContext context, Order? order, bool Function() valid) {
  try {
    final actor = AuthService.currentUser?.id;
    final current = ModalRoute.isCurrentOf(context);
    if (!BookingProbe.live.needsCardFrame(order?.id, current, actor)) {
      return const <Widget>[];
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      bookingProbe((p) {
        if (context.mounted && valid() && actor == AuthService.currentUser?.id) {
          p.card(order, routeCurrent: ModalRoute.isCurrentOf(context));
        }
      });
    });
  } catch (_) {}
  return const <Widget>[];
}
