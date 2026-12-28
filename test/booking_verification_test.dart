import 'dart:async' show Completer;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pwa/services/booking_verification.dart';

void main() {
  testWidgets('reconnect and retry taps share one scheduled read', (t) async {
    final v = BookingVerification();
    final gate = Completer<void>();
    var calls = 0;
    v.require(
        active: () => true,
        refresh: () async {
          calls++;
          await gate.future;
        });
    final first = v.retryNow();
    await v.retryNow();
    await t.pump(const Duration(seconds: 3));
    expect(calls, 1);
    gate.complete();
    await first;
    await t.pump(const Duration(seconds: 5));
    expect(calls, 2);
    v.reset();
    await v.retryNow();
    expect(calls, 2);
  });

  testWidgets('Retry is actionable on a narrow display', (t) async {
    var taps = 0;
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SizedBox(
                width: 260,
                child: Stack(children: [
                  BookingVerificationBanner(onRetry: () => taps++)
                ])))));
    await t.tap(find.text('Retry'));
    expect(taps, 1);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const MaterialApp(
        home: Scaffold(
            body:
                Stack(children: [BookingVerificationBanner(initial: true)]))));
    expect(
        find.textContaining('Checking for an active booking'), findsOneWidget);
    expect(find.text('Retry'), findsNothing);
  });

  test('backward active status waits but a terminal status wins immediately',
      () {
    final v = BookingVerification();
    bool hold(int? driver, int rank) => v.holdRegression(
        bookingId: 1, driverId: driver, currentRank: 4, receivedRank: rank);
    expect(hold(42, 2), isTrue);
    expect(hold(42, 6), isFalse);
    expect(hold(42, 5), isFalse);
    expect(hold(null, 1), isFalse);
  });

  testWidgets('one read at 2,5,10,15,30,30 seconds then stop on success',
      (t) async {
    final verification = BookingVerification();
    var calls = 0;
    void fail() => verification.require(
        active: () => true,
        refresh: () async {
          calls++;
          if (calls == 6) verification.reset();
        });
    fail();
    fail();
    for (final seconds in [2, 5, 10, 15, 30, 30]) {
      final before = calls;
      await t.pump(Duration(seconds: seconds - 1));
      expect(calls, before);
      await t.pump(const Duration(seconds: 1));
      expect(calls, before + 1);
    }
    await t.pump(const Duration(minutes: 1));
    expect(calls, 6);
    expect(verification.pending, isFalse);
  });
  testWidgets('session change cancels queued read', (t) async {
    final verification = BookingVerification();
    var active = true;
    var calls = 0;
    verification.require(
        active: () => active,
        refresh: () async {
          calls++;
        });
    active = false;
    await t.pump(const Duration(seconds: 3));
    expect(calls, 0);
    expect(verification.pending, isFalse);
  });
  testWidgets('reconnect status fits a narrow screen', (t) async {
    await t.pumpWidget(const MaterialApp(
        home: Scaffold(
            body: SizedBox(
                width: 280,
                child: Stack(children: [BookingVerificationBanner()])))));
    expect(find.textContaining('Reconnecting'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
