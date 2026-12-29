import 'package:pwa/services/booking_chat_hint.dart';
import 'dart:async';
import 'dart:math';
import 'package:cloud_firestore/cloud_firestore.dart' hide Order;
import 'package:firebase_auth/firebase_auth.dart' as firebase;
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:pwa/models/order.model.dart';
import 'package:pwa/services/auth.service.dart';
import 'package:pwa/utils/data.dart' show versionCode;

part 'booking_probe.dart';

enum BookingEvent {
  refreshRequested,
  refreshSkipped,
  refreshFailed,
  apiResponse,
  apiError,
  firebaseSnapshot,
  driverMismatch,
  routeError,
  acceptAttempt,
  acceptFailed,
  acceptResponse,
  bookingReceived,
  bookingRemoved,
  bookingDisplayed,
  bookingRecovered,
  appResumed,
  homeEmpty,
  passResponse,
  cancelResponse,
  submitResponse
}

enum BookingReason {
  automatic,
  manual,
  busy,
  accountRead,
  request,
  processing,
  missingDriver,
  wrongDriver,
  emptyResponse,
  unknownStatus,
  failed,
  cancelled,
  passed,
  rejectedAction,
  cleanup,
  unpaid,
  driverSignal,
  pickup,
  dropoff,
  location,
  accept,
  refreshError
}

/// Telemetry is best effort. Never await it from the booking flow or send
/// raw responses, exception text, coordinates, booking codes or chat content.
class BookingDiagnostics {
  BookingDiagnostics(
      {required this.identity, required this.write, required this.clock});
  final int? Function() identity;
  final Future<void> Function(String, Map<String, dynamic>) write;
  final DateTime Function() clock;
  static final instance = BookingDiagnostics(
    clock: DateTime.now,
    identity: () {
      final id = AuthService.currentUser?.id;
      if (id == null ||
          id <= 0 ||
          firebase.FirebaseAuth.instance.currentUser?.uid != 'user_id_$id') {
        return null;
      }
      return id;
    },
    write: (path, data) => FirebaseFirestore.instance
        .collection(path)
        .add(data)
        .then<void>((_) {}),
  );

  static final _safeCode = RegExp(r'^[A-Za-z0-9_-]{1,80}$');
  static const _allowed = {
    'pending',
    'preparing',
    'ready',
    'enroute',
    'ongoing',
    'completed',
    'delivered',
    'successful',
    'failed',
    'cancelled',
    'scheduled',
    'accepted',
    'rejected',
    'declined'
  };
  static String? _status(String? value) => value == null
      ? null
      : _allowed.contains(value)
          ? value
          : 'unknown';
  final _codes = <int, String>{};
  int _sequence = 0, _count = 0, _inFlight = 0, _request = 0;
  int? _actor;
  String? _session;
  DateTime? _window;
  final _recent = <BookingEvent, (String, DateTime)>{};
  int nextRequest() => ++_request;

  void log(BookingEvent event,
      {Order? order,
      String? code,
      int? id,
      int? request,
      int? http,
      BookingReason? reason,
      String? signal,
      int? assigned,
      bool? busy,
      bool? cached,
      bool? pendingWrites,
      Object? error,
      int? actor}) {
    try {
      if (event == BookingEvent.bookingRemoved && (id ?? order?.id) == null) { return; }
      final user = identity();
      if (user == null || (actor != null && user != actor)) return;
      if (bookingProbeEnabled && identical(this, BookingDiagnostics.instance)) {
        bookingProbe((p) => p.observe(event, order, reason, request));
      }
      final now = clock().toUtc();
      if (user != _actor) {
        _actor = user;
        _session = List.generate(
            4,
            (_) => Random.secure()
                .nextInt(1 << 30)
                .toRadixString(16)
                .padLeft(8, '0')).join();
        _recent.clear();
        _codes.clear();
        _sequence = 0;
      }
      if (_window == null || now.difference(_window!).inMinutes >= 1) {
        _window = now;
        _count = 0;
      }
      final important = event == BookingEvent.bookingRemoved ||
          event == BookingEvent.refreshFailed ||
          event == BookingEvent.refreshSkipped ||
          event == BookingEvent.acceptFailed ||
          event == BookingEvent.routeError;
      if (_count >= (important ? 45 : 36) || _inFlight >= 12) return;
      final booking = id ?? order?.id;
      final candidate = code ?? order?.code;
      if (code != null && order != null && order.code != code) return;
      if (booking != null &&
          candidate != null &&
          _codes[booking] != candidate &&
          _safeCode.hasMatch(candidate)) {
        _codes[booking] = candidate;
        if (_codes.length > 8) _codes.remove(_codes.keys.first);
      }
      final known = _codes[booking];
      final path =
          known == null ? 'booking_diagnostics' : 'orders/$known/diagnostics';
      final status = _status(order?.status);
      final remote = _status(signal);
      final key =
          '$booking/$status/$reason/$remote/$assigned/$http/$cached/$busy';
      final prior = _recent[event];
      if (prior != null &&
          prior.$1 == key &&
          now.difference(prior.$2).inMilliseconds < 750) { return; }
      _recent[event] = (key, now);
      final data = <String, dynamic>{
        'app': 'client',
        'platform': kIsWeb ? 'web' : defaultTargetPlatform.name,
        'build': int.tryParse(versionCode ?? '') ?? 0,
        'user_id': user,
        'session': _session,
        'seq': ++_sequence,
        'event': event.name,
        'at': FieldValue.serverTimestamp(),
        'device_at': Timestamp.fromDate(now),
        'bookingDiagnosticExpireAt':
            Timestamp.fromDate(now.add(const Duration(days: 10))),
        if (booking != null && booking > 0) 'booking_id': booking,
        if (request != null) 'request': request,
        if (http != null) 'http': http,
        if (reason != null) 'reason': reason.name,
        if (status != null) 'status': status,
        if (remote != null) 'signal': remote,
        if (assigned != null || order?.driverId != null)
          'driver_id': assigned ?? order?.driverId,
        if (order?.driver?.id != null) 'nested_driver_id': order!.driver!.id,
        if (busy != null) 'busy': busy,
        if (cached != null) 'cached': cached,
        if (pendingWrites != null) 'pending_writes': pendingWrites,
        if (error != null)
          'error': error is TimeoutException
              ? 'timeout'
              : error is FormatException
                  ? 'format'
                  : error is TypeError
                      ? 'type'
                      : error is FirebaseException
                          ? 'firebase'
                          : 'other',
      };
      _count++;
      _inFlight++;
      unawaited(_send(path, data));
    } catch (_) {/* No Firebase session, SDK or telemetry failure. */}
  }

  Future<void> _send(String path, Map<String, dynamic> data) async {
    try {
      await write(path, data);
    } catch (_) {/* Never feed failures back into telemetry. */} finally {
      _inFlight--;
    }
  }
}

/// Records a frame only if its booking still matches when the frame finishes.
class BookingFrameTrace {
  (int?, String?, int?)? _last;
  bool _lost = false;
  int? _previous;
  int? _user;
  void observe(Order? order, bool Function() stillCurrent) {
    try {
      final key = (order?.id, order?.status, AuthService.currentUser?.id);
      if (_user != key.$3) {
        _previous = null;
        _lost = false;
        _user = key.$3;
      }
      if (_last == key) return;
      _last = key;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        try {
          if (_last != key ||
              !stillCurrent() ||
              key.$3 != AuthService.currentUser?.id) { return; }
          final log = BookingDiagnostics.instance;
          if (order?.id == null) {
            bookingProbe((p) => p.card(null));
            if (_previous != null) {
              _lost = true;
              log.log(BookingEvent.homeEmpty, id: _previous);
            }
          } else {
            if (_lost && _previous == order?.id) {
              log.log(BookingEvent.bookingRecovered, order: order);
            }
            _lost = false;
            _previous = order?.id;
            log.log(BookingEvent.bookingDisplayed, order: order);
          }
        } catch (_) {}
      });
    } catch (_) {}
  }
}
