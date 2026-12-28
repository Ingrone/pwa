import 'dart:async';
import 'package:pwa/services/client_updates.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shorebird_code_push/shorebird_code_push.dart';

class _Updater implements ShorebirdUpdater {
  @override
  bool isAvailable = true;
  int checks = 0;
  int statusReads = 0;
  int downloads = 0;
  Patch? active = const Patch(number: 1);
  Patch? next = const Patch(number: 1);
  UpdateStatus result = UpdateStatus.upToDate;
  bool offline = false;
  Completer<void>? pause;

  @override
  Future<Patch?> readCurrentPatch() async {
    statusReads++;
    return active;
  }

  @override
  Future<Patch?> readNextPatch() async => next;
  @override
  Future<UpdateStatus> checkForUpdate({UpdateTrack? track}) async {
    checks++;
    if (offline) throw StateError('offline');
    await pause?.future;
    return result;
  }

  @override
  Future<void> update({UpdateTrack? track}) async {
    downloads++;
    next = const Patch(number: 2);
  }
}

void main() {
  late _Updater engine;
  late ClientUpdates updates;
  setUp(() {
    engine = _Updater();
    updates = ClientUpdates(engine);
  });
  tearDown(() => updates.dispose());

  test('downloaded patch stays pending until engine starts it', () async {
    engine.result = UpdateStatus.outdated;
    await updates.check();
    expect(engine.downloads, 1);
    expect(updates.current, 1);
    expect(updates.status, 'Patch 2 ready to apply');
    engine.active = engine.next;
    await updates.check(localOnly: true);
    expect(updates.status, 'Patch 2 active');
    expect(engine.checks, 1);
  });

  test('offline failure is recoverable and concurrent checks coalesce',
      () async {
    engine.offline = true;
    await updates.check();
    expect(updates.failed, isTrue);
    engine.offline = false;
    engine.pause = Completer<void>();
    final first = updates.check();
    await updates.check();
    expect(engine.checks, 2);
    engine.pause!.complete();
    await first;
    expect(updates.failed, isFalse);
    expect(updates.status, 'Patch 1 active');
  });

  test('manual refresh checks without duplicate downloads', () async {
    engine.result = UpdateStatus.outdated;
    engine.pause = Completer<void>();
    final first = updates.check();
    await updates.check();
    expect(engine.checks, 1);
    engine.pause!.complete();
    await first;
    expect(engine.downloads, 1);
    expect(updates.restartRequired, isTrue);
    engine.result = UpdateStatus.restartRequired;
    await updates.check();
    expect(engine.checks, 2);
    expect(engine.downloads, 1);
  });

  test('no request on an unsupported build', () async {
    engine.isAvailable = false;
    await updates.check();
    expect(engine.checks, 0);
  });

  test('rollback to base also requires a restart', () async {
    engine.result = UpdateStatus.restartRequired;
    engine.next = null;
    await updates.check();
    expect(updates.restartRequired, isTrue);
    expect(engine.downloads, 0);
    engine.active = null;
    await updates.check(localOnly: true);
    expect(updates.status, 'Original release');
  });

  test(
      'defer an unsafe restart and retry after the trip without re-downloading',
      () async {
    var idle = false;
    final attempts = <int>[];
    final live = ClientUpdates(engine,
        canRestart: () async => idle,
        restart: (number) async {
          attempts.add(number);
          return true;
        });
    addTearDown(live.dispose);
    engine.result = UpdateStatus.outdated;
    live.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await live.check();
    expect(live.restartRequired, isTrue);
    expect(attempts, isEmpty);
    idle = true;
    live.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await Future<void>.delayed(Duration.zero);
    expect(attempts, [2]);
    expect(engine.downloads, 1);
  });

  test('backgrounding during the booking check prevents a restart', () async {
    final check = Completer<bool>();
    var attempts = 0;
    final live = ClientUpdates(engine,
        canRestart: () => check.future, restart: (_) async => ++attempts > 0);
    addTearDown(live.dispose);
    engine.result = UpdateStatus.outdated;
    live.didChangeAppLifecycleState(AppLifecycleState.resumed);
    final work = live.check();
    await Future<void>.delayed(Duration.zero);
    live.didChangeAppLifecycleState(AppLifecycleState.paused);
    check.complete(true);
    await work;
    expect(attempts, 0);
  });

  test('restart once after download in foreground', () async {
    final attempts = <int>[];
    final live = ClientUpdates(engine, restart: (number) async {
      expect(engine.downloads, 1);
      attempts.add(number);
      return true;
    });
    addTearDown(live.dispose);
    live.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await live.check();
    expect(attempts, isEmpty);
    engine.result = UpdateStatus.outdated;
    await live.check();
    await live.check();
    live.didChangeAppLifecycleState(AppLifecycleState.resumed);
    expect(attempts, [2]);
  });

  test('a background download waits for foreground before restart', () async {
    final attempts = <int>[];
    final live = ClientUpdates(engine, restart: (number) async {
      attempts.add(number);
      return true;
    });
    addTearDown(live.dispose);
    engine.result = UpdateStatus.outdated;
    live.didChangeAppLifecycleState(AppLifecycleState.paused);
    await live.check();
    expect(attempts, isEmpty);
    live.didChangeAppLifecycleState(AppLifecycleState.resumed);
    expect(attempts, [2]);
  });

  test('a declined restart can retry on resume without another download',
      () async {
    var attempts = 0;
    final live = ClientUpdates(engine, restart: (_) async => ++attempts > 1);
    addTearDown(live.dispose);
    engine.result = UpdateStatus.outdated;
    live.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await live.check();
    expect(attempts, 1);
    live.didChangeAppLifecycleState(AppLifecycleState.paused);
    live.didChangeAppLifecycleState(AppLifecycleState.resumed);
    expect(attempts, 2);
    expect(engine.downloads, 1);
  });

  test('a rollback to the base release never forces restart', () async {
    var attempts = 0;
    final live = ClientUpdates(engine, restart: (_) async {
      attempts++;
      return true;
    });
    addTearDown(live.dispose);
    engine.result = UpdateStatus.restartRequired;
    engine.next = null;
    live.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await live.check();
    expect(live.restartRequired, isTrue);
    expect(live.next, 0);
    expect(attempts, 0);
  });

  testWidgets('no polling while open and one check per background return',
      (tester) async {
    final live = ClientUpdates(engine);
    try {
      live.start();
      live.start();
      live.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await tester.pump();
      expect(live.current, 1);
      await tester.pump(const Duration(seconds: 20));
      expect(engine.statusReads, 1);
      live.didChangeAppLifecycleState(AppLifecycleState.inactive);
      live.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await tester.pump(const Duration(hours: 2));
      expect(engine.checks, 1);

      engine.result = UpdateStatus.outdated;
      live.didChangeAppLifecycleState(AppLifecycleState.hidden);
      live.didChangeAppLifecycleState(AppLifecycleState.paused);
      await tester.pump(const Duration(hours: 1));
      expect(engine.checks, 1);
      live.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await tester.pump();
      live.didChangeAppLifecycleState(AppLifecycleState.resumed);
      expect(engine.checks, 2);
      expect(live.restartRequired, isTrue);

      engine.result = UpdateStatus.restartRequired;
      live.didChangeAppLifecycleState(AppLifecycleState.paused);
      live.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await tester.pump();
      expect(engine.checks, 3);
      expect(engine.downloads, 1);
    } finally {
      live.dispose();
    }
  });
}
