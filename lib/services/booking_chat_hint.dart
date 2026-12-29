/// Notification data is never an authority for booking state or navigation.
class BookingChatHint {
  BookingChatHint._(this.code, this.id);
  final String code;
  final int? id;
  static final _path =
      RegExp(r'^orders/([a-zA-Z0-9_-]{1,80})/customerDriver/chats$');

  static BookingChatHint? parse(Map data) {
    if (!const {'1', 'true'}.contains(data['is_chat']?.toString())) return null;
    final path = data['path'];
    if (path is! String || path.length > 110) return null;
    final code = _path.firstMatch(path)?.group(1);
    if (code == null || code == 'null') return null;
    int? id;
    for (final key in ['order_id', 'booking_id']) {
      if (!data.containsKey(key)) continue;
      final value = int.tryParse(data[key].toString());
      if (value == null || value <= 0 || (id != null && id != value)) {
        return null;
      }
      id = value;
    }
    return BookingChatHint._(code, id);
  }

  bool matches(int? orderId, String? orderCode, int rank) =>
      orderId != null &&
      orderId > 0 &&
      (id == null || id == orderId) &&
      orderCode == code &&
      rank >= 1 &&
      rank <= 4;

  // Resolve only previously observed orders. Never construct a Firestore
  // write path directly from a remote message.
  int? knownId(Map<int, String> codes) {
    for (final entry in codes.entries) {
      if (entry.value == code && (id == null || id == entry.key)) {
        return entry.key;
      }
    }
    return null;
  }
}

/// One read for a burst of foreground messages. No timers or polling at idle.
class ChatRecovery {
  final _cooldown = Stopwatch();
  bool _running = false;
  Future<void> run(Future<void> Function() read) async {
    if (_running ||
        (_cooldown.isRunning &&
            _cooldown.elapsed < const Duration(seconds: 5))) {
      return;
    }
    _running = true;
    _cooldown
      ..reset()
      ..start();
    try {
      await read();
    } catch (_) {
      // A best-effort read must not interrupt notification delivery.
    } finally {
      _running = false;
    }
  }
}
