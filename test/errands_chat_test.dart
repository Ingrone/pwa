import 'package:cloud_firestore/cloud_firestore.dart' hide Order;
import 'package:flutter_test/flutter_test.dart';
import 'package:pwa/models/chat_entity.model.dart';
import 'package:pwa/models/order.model.dart';
import 'package:pwa/models/user.model.dart';
import 'package:pwa/requests/taxi.request.dart';
import 'package:pwa/services/auth.service.dart';
import 'package:pwa/services/errands_chat.service.dart';
import 'package:pwa/view_models/home.vm.dart';
import 'package:shared_preferences/shared_preferences.dart';

typedef Data = Map<String, dynamic>;

// Test doubles only. No live Firebase app is used.
// ignore: subtype_of_sealed_class
class _Ref extends Fake implements DocumentReference<Data> {
  _Ref(this.path);
  @override
  final String path;
}

// ignore: subtype_of_sealed_class
class _Snapshot<T extends Object?> extends Fake implements DocumentSnapshot<T> {
  _Snapshot(this.value);
  final T? value;
  @override
  T? data() => value;
  @override
  bool get exists => value != null;
}

class _Store extends Fake implements FirebaseFirestore {
  final docs = <String, Data>{};
  bool offline = false;
  @override
  DocumentReference<Data> doc(String path) => _Ref(path);
  @override
  Future<T> runTransaction<T>(TransactionHandler<T> handler,
      {Duration timeout = const Duration(seconds: 30),
      int maxAttempts = 5}) async {
    if (offline) throw StateError('Offline');
    return handler(_Transaction(docs));
  }
}

class _Transaction extends Fake implements Transaction {
  _Transaction(this.docs);
  final Map<String, Data> docs;

  @override
  Future<DocumentSnapshot<T>> get<T extends Object?>(
          DocumentReference<T> ref) async =>
      _Snapshot<T>(docs[ref.path] as T?);
  @override
  Transaction set<T>(DocumentReference<T> ref, T data, [SetOptions? options]) {
    docs[ref.path] = data as Data;
    return this;
  }

  @override
  Transaction update(DocumentReference ref, Data data) {
    docs[ref.path]!.addAll(data);
    return this;
  }
}

class _Chat extends ErrandsChatService {
  _Chat(this.store, this.notifications);
  @override
  final _Store store;
  final List<String> notifications;
  @override
  Future<void> notifyDriver(String note, ChatEntity chat) async {
    notifications
        .add(chat.peers.keys.singleWhere((id) => id != chat.mainUser!.id));
  }
}

class _Request extends TaxiRequest {
  int? driverId;
  bool errands = true;
  String note = '  Pick up at Gate 1  ';
  @override
  Future<Order?> ongoingOrderRequest() async => Order(
        id: 1,
        code: 'ABC',
        status: 'pending',
        driverId: driverId,
        userId: 7,
        hasLuggage: errands,
        note: note,
      );
}

class _Home extends HomeViewModel {
  _Home(_Chat chat) : super(errandsChat: chat);
  @override
  Future<void> startHandlingOngoingOrder({bool forceStop = false}) async {}
  @override
  Future<void> loadUIByOngoingOrderStatus(
      {bool forceStop = false, bool forceRedraw = false}) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});
  const path = 'orders/ABC/customerDriver/chats/Activity/errands_';
  const order = 'orders/ABC';
  late _Store store;
  late _Request request;
  late List<String> notifications;

  _Home open() {
    final vm = _Home(_Chat(store, notifications))..taxiRequest = request;
    addTearDown(vm.dispose);
    return vm;
  }

  Future<void> refresh(_Home vm) async {
    await vm.getOngoingOrder();
    await Future<void>.delayed(Duration.zero);
  }

  setUp(() {
    final previous = AuthService.currentUser;
    addTearDown(() => AuthService.currentUser = previous);
    AuthService.currentUser = User(id: 7, name: 'Client');
    notifications = [];
    request = _Request();
    store = _Store();
    store.docs[order] = {
      'status': 'pending',
      'driver_id': '42',
      'user_id': 7,
      'userSeen': false
    };
  });

  test('sends once per assigned driver across refresh and reopen', () async {
    final vm = open();
    await refresh(vm);
    expect(notifications, isEmpty);
    request.driverId = 42;
    await refresh(vm);
    expect(store.docs['${path}42']?['text'], 'Pick up at Gate 1');
    expect(store.docs['${path}42']?['userId'], '7');
    expect(store.docs[order]?['driverSeen'], false);
    expect(store.docs[order]?['userSeen'], false);
    expect(store.docs[order]?['userMessage'], 'Pick up at Gate 1');
    await refresh(vm);
    final reopened = open();
    await refresh(reopened);
    expect(notifications, ['42']);
    request.driverId = 43;
    store.docs[order]!['driver_id'] = 43;
    await refresh(reopened);
    expect(notifications, ['42', '43']);
    expect(store.docs['${path}43']?['text'], 'Pick up at Gate 1');
  });

  test('ignores non-errands, blank notes and stale assignments', () async {
    final vm = open();
    request.driverId = 42;
    request.errands = false;
    await refresh(vm);
    request.errands = true;
    request.note = '   ';
    await refresh(vm);
    request.note = 'Pick up at Gate 1';
    store.docs[order]!['driver_id'] = 43;
    await refresh(vm);
    store.docs[order]!['driver_id'] = 42;
    store.docs[order]!['status'] = 'cancelled';
    await refresh(vm);
    store.docs[order]!['status'] = 'pending';
    store.docs[order]!['user_id'] = 8;
    await refresh(vm);
    expect(store.docs.length, 1);
    expect(notifications, isEmpty);
  });

  test('failed writes can retry on refresh', () async {
    final vm = open();
    request.driverId = 42;
    store.offline = true;
    await refresh(vm);
    expect(notifications, isEmpty);
    store.offline = false;
    await refresh(vm);
    expect(notifications, ['42']);
  });
}
