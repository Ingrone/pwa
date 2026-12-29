import 'package:flutter_test/flutter_test.dart';
import 'package:pwa/services/notification_delivery_guard.dart';

void main() {
  test('a failed local display allows the same message to be retried', () {
    final guard = NotificationDeliveryGuard();
    final ticket = guard.reserve('a')!;
    expect(guard.reserve('a'), isNull);
    expect(guard.reserve('b'), isNotNull);
    guard.failed('a', ticket);
    expect(guard.reserve('a'), isNotNull);
    expect(guard.reserve('b'), isNull);
  });

  test('a stale failure cannot remove a newer reservation', () {
    var now = DateTime.utc(2026);
    final guard = NotificationDeliveryGuard(clock: () => now);
    final first = guard.reserve('a')!;
    now = now.add(const Duration(minutes: 5));
    expect(guard.reserve('a'), isNull);
    now = now.add(const Duration(seconds: 1));
    expect(guard.reserve('a'), isNotNull);
    guard.failed('a', first);
    expect(guard.reserve('a'), isNull);
  });
}
