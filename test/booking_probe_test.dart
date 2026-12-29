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
  test('chat path resolves only known booking codes in this account', () {
    p.emit(TracePoint.cardBuilt, id: 31, code: 'abc');
    const message = (messageId: 'demo',sentTime: null,
      data: {'is_chat':'1','path':'orders/abc/customerDriver/chats'});
    p.notification(TracePoint.pushForeground, message);
    expect(rows.last['booking_id'],31);
    expect(paths.last,'orders/abc/diagnostics');
    expect(rows.last.containsKey('path'),isFalse);
    actor = 2;
    expect(p.authenticate(),isTrue);
    p.notification(TracePoint.pushForeground, message);
    expect(rows.last['booking_id'],isNull);
    expect(paths.last,'booking_diagnostics');
  });
  test('reserve a missing-card incident after normal telemetry fills up', () async {
    for (var n=1; n<=32; n++) {
      p.emit(TracePoint.cardBuilt, id:n, critical:true);
      await Future<void>.delayed(Duration.zero);
    }
    p.notification(TracePoint.pushForeground, (
      messageId:'msg',sentTime:null,
      data:{'is_chat':'1','path':'orders/abc/customerDriver/chats'}));
    expect(rows.last['event'],'chatNoCard');
    expect(rows.last['critical'],true);
    expect(rows.last.containsKey('booking_id'),isFalse);
  });
  tearDown(() => p.disposeHome());

  test('unchanged home skips redundant loading and card observations', () {
    final order = Order(id: 36400, status: 'preparing');
    int checks = 0, frames = 0;
    for (int i = 0; i < 1000; i++) {
      if (p.needsLoadingCheck(false, order.id, actor)) {
        checks++;
        p.loading(false, order.id);
      }
      if (p.needsCardFrame(order.id, true, actor)) {
        frames++;
        p.card(order, routeCurrent: true);
      }
    }
    expect(checks, 0);
    expect(frames, 1);
    expect(events(), ['cardBuilt']);
    expect(p.needsCardFrame(order.id, false, actor), isTrue);
    p.card(order, routeCurrent: false);
    expect(p.needsCardFrame(order.id, false, actor), isFalse);
    expect(p.needsCardFrame(order.id, true, actor), isTrue);
    p.card(order, routeCurrent: true);
    p.lifecycle(AppLifecycleState.paused);
    p.lifecycle(AppLifecycleState.resumed);
    expect(p.needsCardFrame(order.id, true, actor), isTrue);
    p.card(order, routeCurrent: true);
    expect(p.needsCardFrame(42, true, actor), isTrue);
    expect(p.needsCardFrame(order.id, true, 2), isTrue);
    p.disposeHome();
    expect(p.needsCardFrame(order.id, true, actor), isTrue);
  });

  testWidgets('loading guard rearms on resume, change and cancellation', (t) async {
    expect(p.needsLoadingCheck(true, 7, actor), isTrue);
    p.loading(true, 7);
    expect(p.needsLoadingCheck(true, 7, actor), isFalse);
    expect(p.needsLoadingCheck(true, 8, actor), isTrue);
    expect(p.needsLoadingCheck(false, 7, actor), isTrue);
    p.lifecycle(AppLifecycleState.paused);
    p.lifecycle(AppLifecycleState.resumed);
    expect(p.needsLoadingCheck(true, 7, actor), isTrue);
    p.loading(true, 7);
    await t.pump(const Duration(seconds: 16));
    expect(events().where((e) => e == 'loadingStuck'), hasLength(1));
    expect(p.needsLoadingCheck(true, 7, actor), isFalse);
    expect(p.needsLoadingCheck(false, 7, actor), isTrue);
    p.loading(false, 7);
    expect(p.needsLoadingCheck(true, 7, actor), isTrue);
  });
  test('background chat does not imply there was no card or a 24 hour delay', () async {
    final trace=p.notification(TracePoint.pushBackground,(
      data:<String,dynamic>{'is_chat':'1'}, messageId:'sample',
      sentTime:DateTime.fromMillisecondsSinceEpoch(0)));
    expect(rows.first['duration_ms'],isNull);
    expect(events(),contains('chatReceived'));
    expect(events(),isNot(contains('chatNoCard')));
    await p.observeBackgroundPatch(trace,() async=>throw StateError('unavailable'));
    expect(p.patch,isNull);
    await p.observeBackgroundPatch(trace,() async=>3);
    expect(rows.last['event'],'patchRead');
    expect(rows.last['patch'],3);
    expect(rows.last['request'],trace);
  });
  test('a late patch read never attaches a notification to a new account', () async {
    final patch=Completer<int?>();
    final wait=p.observeBackgroundPatch(8,()=>patch.future);
    actor=2;
    patch.complete(3);
    await wait;
    expect(rows,isEmpty);
  });
  testWidgets('deadline does not also report a stuck refresh', (t) async {
    final n=p.start(TracePoint.currentRequest);
    await t.pump(const Duration(seconds:15));
    p.finish(n,localFailure:'deadline',http:408);
    await t.pump(const Duration(seconds:4));
    expect(events(),isNot(contains('refreshStuck')));
    p.start(TracePoint.currentRequest);
    await t.pump(const Duration(seconds:18));
    expect(events().where((e)=>e=='refreshStuck'),hasLength(1));
  });
  testWidgets('local deadline is not HTTP 400 or server 408', (t) async {
    for (final (kind,code,point,flag) in [
      ('deadline',408,'requestTimeout',true),
      ('receiveTimeout',503,'requestTimeout',false),
      ('connectionTimeout',408,'requestTimeout',false),
      ('cancel',0,'transportFailure',true),
      ('connectionError',503,'transportFailure',false),
      (null,400,'requestFailed',null),
      (null,408,'requestTimeout',null),
    ]){
      final n=p.start(TracePoint.currentRequest);
      p.finish(n,http:code,localFailure:kind);
      expect(rows.last['request'],n);
      expect(rows.last['event'],point);
      expect(rows.last['flag'],flag);
      expect(rows.last['http'],kind==null?code:null);
      await t.pump();
    }
  });
  testWidgets('covered card, resume and retry observations are correlated', (t) async {
    final order=Order(id:36400,status:'preparing');
    p.card(order,routeCurrent:true);
    p.lifecycle(AppLifecycleState.paused);
    p.lifecycle(AppLifecycleState.resumed);
    p.card(order,routeCurrent:false);
    expect(rows.last['event'],'cardOffstage');
    expect(rows.last['flag'],false);
    await t.pump();
    p.card(order,routeCurrent:true);
    expect(rows.last['event'],'cardRestored');
    expect(rows.last['duration_ms'],isNotNull);
    p.card(order,routeCurrent:true);
    expect(events().where((e)=>e=='cardRestored'),hasLength(1));
    for(final source in [null,true,false]){
      final n=p.retryStarted(manual:source);
      expect(rows.last['flag'],source);
      p.retryFinished(n,true);
      expect(rows.last['request'],n);
      expect(rows.last['event'],'signalRefresh');
      expect(rows.last['flag'],true);
      await t.pump();
    }
  });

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
