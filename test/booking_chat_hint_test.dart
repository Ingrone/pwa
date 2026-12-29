import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:pwa/services/booking_chat_hint.dart';

void main() {
  const data = {'is_chat': '1', 'path': 'orders/example/customerDriver/chats'};
  test('only an order chat with an exact path is eligible', () {
    for (final item in [
      {...data, 'is_chat': '0'},
      {...data, 'path': 'orders/../customerDriver/chats'},
      {...data, 'path': 'orders/example/customerDriver/chats/Activity'},
      {...data, 'path': 'orders/null/customerDriver/chats'},
      {...data, 'order_id': '8', 'booking_id': '12'},
      {...data, 'booking_id': '0'}
    ]) {
      expect(BookingChatHint.parse(item), isNull);
    }
  });
  test('match only active API results with consistent code and ID', () {
    final hint = BookingChatHint.parse({...data, 'order_id': 12})!;
    expect(hint.matches(12, 'example', 1), isTrue);
    expect(hint.matches(12, 'example', 4), isTrue);
    expect(hint.matches(12, 'other', 1), isFalse);
    expect(hint.matches(13, 'example', 1), isFalse);
    for (final rank in [0, 5, 6]) {
      expect(hint.matches(12, 'example', rank), isFalse);
    }
    expect(hint.knownId({13: 'example'}), isNull);
  });
  test('a burst coalesces into one read even on failure', () async {
    final gate = ChatRecovery();
    final pending = Completer<void>();
    int calls = 0;
    Future<void> read() async {
      calls++;
      await pending.future;
    }

    final first = gate.run(read);
    await gate.run(read);
    pending.completeError(StateError('unavailable'));
    await first;
    await gate.run(read);
    expect(calls, 1);
  });
}
