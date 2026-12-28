import 'dart:async';
import 'package:pwa/services/booking_diagnostics.dart';
import 'package:pwa/models/order.model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/widgets.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  int? actor;
  late BookingProbe p;
  late List<Map<String, dynamic>> rows;
  late List<String> paths;
  late BookingDiagnostics sink;
  List<Object?> events() => rows.map((d) => d['event']).toList();
  setUp(() {
    actor = 1;
    rows = [];
    paths = [];
    sink = BookingDiagnostics(
        identity: () => actor,
        clock: DateTime.now,
        write: (path, row) async {
          paths.add(path);
          rows.add(row);
        });
    p = BookingProbe(sink);
    expect(p.authenticate(), true);
  });
  tearDown(() => p.disposeHome());
  test('disabled and missing Firebase never escape into the caller', () {
    bool called = false;
    expect(
        () => bookingProbe((_) {
              called = true;
              throw StateError('test');
            }),
        returnsNormally);
    if (!bookingProbeEnabled) expect(called, false);
    actor = null;
    expect(p.authenticate(), false);
    p.emit(TracePoint.submitStart);
    expect(rows, isEmpty);
  });
  testWidgets('sound, failed fetch and absent card report one incident',
      (tester) async {
    p.sound({'order_id': 123, 'message': 'private'}, false);
    p.playbackSample(() => true);
    final n = p.start(TracePoint.currentRequest);
    p.finish(n, http: 500, body: {'order': null});
    await tester.pump(const Duration(seconds: 6));
    expect(
        events(),
        containsAllInOrder([
          'soundRequested',
          'currentRequest',
          'noActiveBooking',
          'playerSample',
          'soundWithoutCard'
        ]));
    expect(rows.last['booking_id'], 123);
    expect(rows.last['critical'], true);
    expect(rows.toString(), isNot(contains('private')));
    expect(paths.last, 'booking_diagnostics');
  });
  testWidgets('card suppresses timeout, account switch cancels stale events',
      (tester) async {
    p.sound({'order_id': '123'}, false);
    p.card(Order(id: 123, code: 'abc'));
    await tester.pump(const Duration(seconds: 6));
    expect(events(), isNot(contains('soundWithoutCard')));
    p.expectBooking(321);
    actor = 2;
    await tester.pump(const Duration(seconds: 6));
    expect(events(), isNot(contains('assignmentWithoutCard')));
    p.emit(TracePoint.pushOpened, id: 123);
    expect(paths.last, 'booking_diagnostics');
    expect(rows.first['session'], isNot(rows.last['session']));
  });
  testWidgets('no action in background or after dispose', (tester) async {
    p.expectBooking(9);
    p.lifecycle(AppLifecycleState.paused);
    await tester.pump(const Duration(seconds: 10));
    expect(events(), isNot(contains('assignmentWithoutCard')));
    p.lifecycle(AppLifecycleState.resumed);
    p.start(TracePoint.spotStart);
    p.disposeHome();
    await tester.pump(const Duration(seconds: 20));
    expect(events(), isNot(contains('submitStuck')));
  });
  testWidgets('critical delivery evidence survives routine event saturation', (t) async {
    for (int i=1;i<=40;i++){
      p.emit(TracePoint.cardBuilt,id:i,critical:true);
      await t.pump();
    }
    expect(rows.length,32);
    for (int i=1;i<=6;i++){
      p.emit(TracePoint.pushBackground,id:i,critical:true);
      await t.pump();
    }
    expect(rows.length,36);
    expect(rows.last['event'],'pushBackground');
    expect(rows.last['dropped'],8);
  });
  testWidgets('blocked writes bounded independently of v1', (tester) async {
    final done = Completer<void>();
    int writes = 0;
    final blocked = BookingProbe(BookingDiagnostics(
        identity: () => 1,
        clock: DateTime.now,
        write: (path, row) {
          writes++;
          return done.future;
        }));
    blocked.authenticate();
    for (int i = 0; i < 100; i++) {
      blocked.emit(TracePoint.tokenFailed, id: i);
    }
    expect(writes, 6);
    for (int i = 0; i < 100; i++) {
      blocked.emit(TracePoint.activeClearedOnError, id: i, critical: true);
    }
    expect(writes, 8);
    done.complete();
    await tester.pump();
    blocked.disposeHome();
  });
  testWidgets('denied writes stay isolated and failures are counted',
      (tester) async {
    final denied = BookingProbe(BookingDiagnostics(
        identity: () => 1,
        clock: DateTime.now,
        write: (path, row) async {
          rows.add(row);
          throw StateError('denied');
        }));
    denied.authenticate();
    denied.emit(TracePoint.pushLaunch);
    await tester.pump();
    denied.emit(TracePoint.pushOpened);
    expect(rows.last['write_failures'], 1);
    await tester.pump();
  });
  testWidgets('concurrent response order and safe body extraction',
      (tester) async {
    final a = p.start(TracePoint.currentRequest);
    final b = p.start(TracePoint.currentRequest);
    p.finish(b, http: 200, body: {
      'order': {'id': 23, 'code': 'safeID', 'phone': 'private'}
    });
    expect(paths.last, 'orders/safeID/diagnostics');
    p.finish(a, http: 500, body: {'order': null, 'message': 'private'});
    expect(events(), containsAll(['requestFailed', 'lateResult']));
    expect(rows.toString(), isNot(contains('private')));
    await tester.pump(const Duration(seconds: 20));
    expect(events(), isNot(contains('refreshStuck')));
  });
  testWidgets('live removal is tracked separately from normal completion',
      (tester) async {
    final active =
        Order(id: 99, code: 'test123', status: 'preparing', total: 120);
    p.observe(
        BookingEvent.bookingRemoved, active, BookingReason.refreshError, 1);
    p.observe(BookingEvent.bookingRemoved, Order(id: 100, status: 'delivered'),
        BookingReason.refreshError, 2);
    expect(events().where((e) => e == 'activeClearedOnError').length, 1);
    p.snapshot(active, {
      'status': 'unsafe text',
      'total': 100,
      'cancel_request_status': 'anything'
    });
    expect(events(), containsAll(['fareDifference', 'cancelNoCard']));
    expect(rows.toString(), isNot(contains('unsafe text')));
    expect(rows.toString(), isNot(contains('anything')));
    expect(active.total, 120);
    expect(active.status, 'preparing');
  });
}
