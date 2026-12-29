/// Suppress concurrent deliveries as well as recently displayed notifications.
/// Failed attempts release only their own reservation.
class NotificationDeliveryGuard {
  NotificationDeliveryGuard({DateTime Function()? clock})
      : _clock = clock ?? DateTime.now;
  final DateTime Function() _clock;
  final _entries = <String, (DateTime, Object)>{};

  Object? reserve(String key) {
    final now = _clock();
    _entries.removeWhere((_, entry) =>
        now.difference(entry.$1) > const Duration(minutes: 5));
    if (_entries.containsKey(key)) return null;
    // Bound memory even if a device receives a burst of distinct messages.
    if (_entries.length >= 128) _entries.remove(_entries.keys.first);
    final ticket = Object();
    _entries[key] = (now, ticket);
    return ticket;
  }

  void failed(String key, Object ticket) {
    if (identical(_entries[key]?.$2, ticket)) _entries.remove(key);
  }
}
