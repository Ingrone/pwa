import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:dash_chat_2/dash_chat_2.dart';
import 'package:flutter/foundation.dart';
import 'package:pwa/models/chat.model.dart';
import 'package:pwa/models/chat_entity.model.dart';
import 'package:pwa/services/chat.service.dart';
import 'package:pwa/utils/data.dart' show fbStore;

class ErrandsChatService {
  final _sendingOrSent = <String>{};

  FirebaseFirestore get store => fbStore;

  Future<void> notifyDriver(String note, ChatEntity chat) async {
    await ChatService.sendChatMessage(note, chat);
  }

  Future<void> sendOnce({
    required String code,
    required int driverId,
    required String note,
    required ChatEntity chat,
    required bool Function() isCurrent,
  }) async {
    final sender = chat.mainUser!;
    final path = '${chat.path}/Activity/errands_$driverId';
    if (!_sendingOrSent.add(path)) return;

    try {
      final order = store.doc('orders/$code');
      final message = store.doc(path);
      // Firestore can rerun the transaction. Only notify after a new commit.
      final created = await store.runTransaction<bool?>((tx) async {
        if ((await tx.get(message)).exists) return false;
        final data = (await tx.get(order)).data();
        if (data == null ||
            !isCurrent() ||
            '${data['driver_id']}' != '$driverId' ||
            (data['user_id'] != null && '${data['user_id']}' != sender.id) ||
            !const {'pending', 'preparing', 'ready', 'enroute', 'ongoing'}
                .contains(data['status']?.toString().toLowerCase())) {
          return null;
        }
        tx.set(
            message,
            Chat.jsonFrom(ChatMessage(
              text: note,
              user: sender.toChatUser(),
              createdAt: DateTime.now().toUtc(),
            )));
        tx.update(order, {'driverSeen': false, 'userMessage': note});
        return true;
      });
      if (created == null) _sendingOrSent.remove(path);
      if (created != true || !isCurrent()) return;
    } catch (error) {
      _sendingOrSent.remove(path);
      debugPrint('Errands chat write failed: ${error.runtimeType}');
      return;
    }

    try {
      await notifyDriver(note, chat);
    } catch (error) {
      debugPrint('Errands notification failed: ${error.runtimeType}');
    }
  }
}
