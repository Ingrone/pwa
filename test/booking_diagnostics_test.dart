import 'dart:async';
import 'package:pwa/services/booking_diagnostics.dart';
import 'package:pwa/models/order.model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cloud_firestore/cloud_firestore.dart' show Timestamp;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('routes before and after booking, redacts inputs, rotates session',
      () async {
    int? user = 1;
    final paths = <String>[];
    final data = <Map<String, dynamic>>[];
    final now = DateTime.utc(2026);
    final service = BookingDiagnostics(
        identity: () => user,
        clock: () => now,
        write: (p, v) async {
          paths.add(p);
          data.add(v);
        });
    service.log(BookingEvent.refreshRequested);
    final order =
        Order(id: 123, code: 'testCode', status: 'pending', driverId: 2);
    service.log(BookingEvent.bookingReceived, order: order);
    service.log(BookingEvent.acceptFailed,
        id: 123, error: Exception('secret'), signal: 'raw phone');
    expect(paths, [
      'booking_diagnostics',
      'orders/testCode/diagnostics',
      'orders/testCode/diagnostics'
    ]);
    expect(data.toString(), isNot(contains('secret')));
    expect(data.toString(), isNot(contains('raw phone')));
    expect(
        (data.first['bookingDiagnosticExpireAt'] as Timestamp).toDate().toUtc(),
        now.add(const Duration(days: 10)));
    user = 2;
    service.log(BookingEvent.bookingRemoved, order: order, actor: 1);
    service.log(BookingEvent.refreshRequested, id: 123);
    expect(paths.length, 4);
    expect(paths.last, 'booking_diagnostics');
    expect(data.first['session'], isNot(data.last['session']));
    user = null;
    service.log(BookingEvent.appResumed);
    expect(paths.length, 4);
  });
  test('failed writes never propagate and rate limiting resets', () async {
    int count = 0;
    var now = DateTime.utc(2026);
    final service = BookingDiagnostics(
        identity: () => 1,
        clock: () => now,
        write: (p, v) async {
          count++;
          throw StateError('denied');
        });
    for (int i = 0; i < 100; i++) {
      service.log(BookingEvent.refreshRequested, id: i);
      await Future<void>.delayed(Duration.zero);
    }
    expect(count, 36);
    service.log(BookingEvent.bookingRemoved, id: 1);
    service.log(BookingEvent.bookingRemoved, id: 1);
    expect(count, 37);
    now = now.add(const Duration(minutes: 1));
    service.log(BookingEvent.refreshRequested);
    expect(count, 38);
  });
  test('bounded in-flight uploads and unavailable auth', () {
    final pending = Completer<void>();
    int count = 0;
    final service = BookingDiagnostics(
        identity: () => 1,
        clock: DateTime.now,
        write: (p, v) {
          count++;
          return pending.future;
        });
    for (int i = 1; i < 40; i++) {
      service.log(BookingEvent.refreshRequested, id: i);
    }
    expect(count, 12);
    pending.complete();
    BookingDiagnostics(
        identity: () => throw StateError('no SDK'),
        clock: DateTime.now,
        write: (p, v) async {
          count++;
        }).log(BookingEvent.refreshRequested);
    expect(count, 12);
  });
}
