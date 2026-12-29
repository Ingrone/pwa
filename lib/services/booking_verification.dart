import 'dart:async';
import 'package:flutter/material.dart';

/// Retry only the read. A failed write must never be replayed by this timer.
class BookingVerification {
  static const _delays = [2, 5, 10, 15, 30];
  Timer? _timer;
  int _attempt = 0;
  bool pending = false;
  (int, int)? _regression;
  final _age = Stopwatch();

  // A read can still be cached even if it began after a successful write.
  // Recheck a backward transition for the same assignment once the server
  // cache has expired. A new driver, removal or terminal state wins now.
  bool holdRegression({
    required int? bookingId,
    required int? driverId,
    required int currentRank,
    required int receivedRank,
  }) {
    if (bookingId == null ||
        driverId == null ||
        currentRank > 5 ||
        receivedRank < 1 ||
        receivedRank >= currentRank) {
      _regression = null;
      return false;
    }
    if (_regression != (bookingId, driverId)) {
      _regression = (bookingId, driverId);
      _age
        ..reset()
        ..start();
    }
    return _age.elapsed < const Duration(seconds: 7);
  }

  int _generation = 0;
  Future<void> Function()? _run;

  // Manual retry and reconnect share the scheduled read. A fired or
  // cancelled timer is not eligible for a second concurrent attempt.
  bool? manualRetry;
  Future<void> retryNow({bool manual = true}) async {
    final run = _run;
    if (!pending || run == null || _timer?.isActive != true) return;
    _timer!.cancel();
    manualRetry = manual;
    await run();
  }

  void require(
      {required bool Function() active,
      required Future<void> Function() refresh}) {
    pending = true;
    if (_timer != null || !active()) return;
    final generation = _generation;
    final delay = _delays[_attempt];
    if (_attempt < _delays.length - 1) _attempt++;
    _run = () async {
      if (!active() || generation != _generation) {
        reset();
        return;
      }
      try {
        await refresh();
      } catch (_) {
        // A failed read stays unverified.
      } finally {
        if (generation == _generation) {
          manualRetry = null;
          _timer = null;
          if (pending) require(active: active, refresh: refresh);
        }
      }
    };
    _timer = Timer(Duration(seconds: delay), _run!);
  }

  void reset() {
    _regression = null;
    _age.stop();
    _generation++;
    manualRetry = null;
    _run = null;
    _timer?.cancel();
    _timer = null;
    _attempt = 0;
    pending = false;
  }
}

class BookingVerificationBanner extends StatelessWidget {
  const BookingVerificationBanner(
      {super.key, this.onRetry, this.initial = false});
  final VoidCallback? onRetry;
  final bool initial;

  @override
  Widget build(BuildContext context) => Positioned(
        top: initial ? 0 : 84,
        left: 0,
        right: 0,
        child: SafeArea(
          bottom: false,
          child: Material(
            color: const Color(0xff493408),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 12),
              child: Row(children: [
                Expanded(
                    child: Semantics(
                  liveRegion: true,
                  child: Text(
                    initial
                        ? 'Checking for an active booking…'
                        : 'Reconnecting… Booking actions are paused.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        color: Colors.white, fontWeight: FontWeight.w600),
                  ),
                )),
                if (!initial && onRetry != null)
                  TextButton(
                      onPressed: onRetry,
                      style:
                          TextButton.styleFrom(foregroundColor: Colors.white),
                      child: const Text('Retry')),
              ]),
            ),
          ),
        ),
      );
}
