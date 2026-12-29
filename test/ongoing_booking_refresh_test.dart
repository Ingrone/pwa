import 'dart:ui' show AppLifecycleState;
import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pwa/constants/api.dart';
import 'package:pwa/constants/strings.dart';
import 'package:pwa/models/api_response.model.dart';
import 'package:pwa/models/coupon.model.dart';
import 'package:pwa/models/order.model.dart';
import 'package:pwa/models/service_option.dart';
import 'package:pwa/models/taxi_order.model.dart';
import 'package:pwa/models/user.model.dart';
import 'package:pwa/models/vehicle_type.model.dart';
import 'package:pwa/requests/taxi.request.dart';
import 'package:pwa/services/auth.service.dart';
import 'package:pwa/utils/data.dart' show bookingId;
import 'package:pwa/view_models/home.vm.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _CurrentOrderRequest extends TaxiRequest {
  _CurrentOrderRequest(this.status, this.body, {this.lastOrder});

  final int status;
  final Object? body;
  final Order? lastOrder;

  @override
  Future<Response> get(
    String url, {
    Map<String, dynamic>? queryParameters,
    bool includeHeaders = true,
  }) async {
    expect(url, Api.bookingCurrent);
    expect(includeHeaders, isTrue);
    return Response(
      requestOptions: RequestOptions(path: url),
      statusCode: status,
      data: body,
    );
  }

  @override
  Future<Order?> lastOrderRequest() async => lastOrder;
}

class _BookingSubmissionRequest extends TaxiRequest {
  _BookingSubmissionRequest({this.expectedTotal = 150});

  final double expectedTotal;
  final booking = Completer<ApiResponse>();
  Order? currentOrder;
  Completer<Order?>? delayedOrder;
  Map<String, dynamic>? submittedParams;

  @override
  Future<ApiResponse> placeNewOrderRequest({
    required Map<String, dynamic> params,
  }) {
    expect(params['total'], expectedTotal);
    submittedParams = params;
    return booking.future;
  }

  @override
  Future<Order?> ongoingOrderRequest() async {
    reads++;
    return delayedOrder?.future ?? currentOrder;
  }
  int reads = 0;
}

class _BookingFareHomeViewModel extends HomeViewModel {
  @override
  int? get providerPaymentId => 8;

  @override
  Future<void> startHandlingOngoingOrder({bool forceStop = false}) async {}

  @override
  Future<void> loadUIByOngoingOrderStatus({
    bool forceStop = false,
    bool forceRedraw = false,
  }) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});
  setUp(() => bookingId = 0);
  for (final scenario in ['matching','partial','background','other user','other order','cancelled','logout','offline','empty','active']) {
    testWidgets('foreground chat recovery: $scenario', (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final user = AuthService.currentUser;
      final token = AuthService.bearerToken;
      AuthService.currentUser = null;
      final api = _BookingSubmissionRequest()..delayedOrder=Completer<Order?>();
      final vm = _BookingFareHomeViewModel()..taxiRequest=api;
      await vm.initialise();
      addTearDown(() {
        vm.dispose();
        AuthService.currentUser = user;
        AuthService.bearerToken = token;
      });
      AuthService.currentUser = User(id:7,name:'Fixture');
      AuthService.bearerToken = 'test';
      const data = {'is_chat':'1','path':'orders/abc/customerDriver/chats'};
      if (scenario == 'active') vm.ongoingOrder=Order(id:22,code:'other',status:'ready');
      final read = HomeViewModel.recoverBookingChat(data);
      final duplicate = HomeViewModel.recoverBookingChat(data);
      await tester.pump(const Duration(milliseconds:400));
      if (scenario=='active') {
        expect(api.reads,0);
        expect(vm.ongoingOrder?.id,22);
        return;
      }
      expect(api.reads,1);
      if(scenario=='background') tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      if (scenario=='logout') AuthService.currentUser = null;
      if (scenario=='offline') {
        api.delayedOrder!.completeError(StateError('offline'));
      } else {
        api.delayedOrder!.complete(scenario=='empty'? null : Order(id:13,taxiOrder:scenario=='partial'?null:TaxiOrder(),
            userId:scenario=='other user'?8:7,code:scenario=='other order'?'other':'abc',
            status:scenario=='cancelled'?'cancelled':'preparing'));
      }
      await Future.wait([read, duplicate]);
      expect(vm.ongoingOrder?.id,scenario=='matching'?13:null);
      expect(vm.bookingUnverified,isFalse);
    });
  }
  test('resume reads once for active trips and skips completed receipts',() async {
    final saved=AuthService.currentUser;
    AuthService.currentUser=null;
    addTearDown(()=>AuthService.currentUser=saved);
    final api=_BookingSubmissionRequest()..delayedOrder=Completer<Order?>();
    final vm=_BookingFareHomeViewModel()..taxiRequest=api;
    await vm.initialise();
    addTearDown(vm.dispose);
    AuthService.currentUser=User(id:7,name:'Fixture');
    await vm.refreshAfterBackground();
    expect(api.reads,0);
    vm.ongoingOrder=Order(id:36400,code:'abc',status:'preparing');
    final read=vm.refreshAfterBackground();
    await vm.refreshAfterBackground();
    expect(api.reads,1);
    api.delayedOrder!.complete(Order(id:36400,code:'abc',status:'ready'));
    await read;
    expect(vm.ongoingOrder?.status,'ready');
    vm.ongoingOrder!.status='delivered';
    await vm.refreshAfterBackground();
    expect(api.reads,1);
  });
  test('map and Home share the same startup booking check',() async {
    final saved=AuthService.currentUser;
    AuthService.currentUser=User(id:7,name:'Fixture');
    addTearDown(()=>AuthService.currentUser=saved);
    final api=_BookingSubmissionRequest()..delayedOrder=Completer<Order?>();
    final vm=_BookingFareHomeViewModel()..taxiRequest=api;
    final a=vm.ensureInitialOngoingOrderLoaded();
    final b=vm.ensureInitialOngoingOrderLoaded();
    expect(vm.bookingActionsPaused,isTrue);
    expect(api.reads,1);
    api.delayedOrder!.complete(Order(id:92,code:'abc',status:'preparing'));
    await Future.wait([a,b]);
    expect(vm.ongoingOrder?.id,92);
    expect(vm.bookingActionsPaused,isFalse);
    expect(api.reads,1);
  });

  test('failed current order read pauses cancellation and rebooking until verified', () async {
    final vm = _BookingFareHomeViewModel()
      ..ongoingOrder = Order(id:42,code:'test',status:'pending')
      ..taxiRequest = _CurrentOrderRequest(503, {'message':'offline'});
    await vm.getOngoingOrder();
    expect(vm.bookingActionsPaused, isTrue);
    await vm.processAcceptedCancelRequestCancel();
    await vm.processAcceptedCancelRequestRebook();
    expect(vm.ongoingOrder?.id, 42);
    vm.taxiRequest = _CurrentOrderRequest(200, {'order':null});
    await vm.getOngoingOrder();
    expect(vm.bookingActionsPaused, isFalse);
  });
  for (final error in [true, false]) {
    test('late refresh cannot remove a newly arrived order (error=$error)', () async {
      final delayed = Completer<Order?>();
      final vm = _BookingFareHomeViewModel()
        ..taxiRequest = (_BookingSubmissionRequest()..delayedOrder = delayed);
      final pending = vm.getOngoingOrder();
      final newer = Order(id: 23, code: 'new', status: 'pending');
      vm.ongoingOrder = newer;
      if (error) {
        delayed.completeError(StateError('offline'));
      } else {
        delayed.complete(null);
      }
      await pending;
      expect(vm.ongoingOrder, same(newer));
    });
  }

  test('restored ongoing errands show the note until the trip ends', () async {
    final vm = _BookingFareHomeViewModel()
      ..taxiRequest = _CurrentOrderRequest(200, {
        'order': {
          'id': 123,
          'code': 'SYNTHETIC',
          'status': 'ongoing',
          'driver_id': 42,
          'note': '  Gate 1  ',
          'taxi_order': {'luggage_fee': '30.00'},
        },
      });
    addTearDown(vm.dispose);
    await vm.getOngoingOrder();
    expect(vm.ongoingOrder?.status, 'enroute');
    expect(vm.activeErrandsNote, 'Gate 1');
    vm.ongoingOrder!.status = 'delivered';
    expect(vm.activeErrandsNote, isNull);
    vm.ongoingOrder = Order(id: 124, status: 'pending', note: 'Other note');
    expect(vm.activeErrandsNote, isNull);
  });

  for (final partner in [false, true]) {
    test('Errands sends its note and base fare for partner=$partner', () async {
      final previousUser = AuthService.currentUser;
      final previousSettings = AppStrings.homeSettingsObject;
      AuthService.currentUser =
          User(id: 123, name: 'Test', isProvider: partner);
      AppStrings.homeSettingsObject = {'hasLuggageFee': '35'};
      addTearDown(() {
        AuthService.currentUser = previousUser;
        AppStrings.homeSettingsObject = previousSettings;
      });
      final baseFare = partner ? 114.0 : 100.0;
      final request = _BookingSubmissionRequest(expectedTotal: baseFare);
      final vm = _BookingFareHomeViewModel()
        ..selectedVehicle = VehicleType(
          total: 100,
          partnerFee: partner ? 4 : null,
          partnerMarkupAmount: partner ? 10 : null,
        )
        ..taxiRequest = request;
      addTearDown(vm.dispose);
      vm.selectErrandsBooking(true);
      expect(vm.displayedPreBookingFare, baseFare + 35);
      expect(vm.usesEstimatedErrandsFee, isFalse);
      vm.errandsNoteController.text = '  \n  ';
      await vm.placeNewOrder(manageLoading: false);
      expect(request.submittedParams, isNull);

      expect(vm.invalidErrandsNote, isTrue);
      expect(vm.errandsNoteController.text, isEmpty);

      vm.errandsNoteController.text = '  Pick  ';
      await vm.processNewOrder();
      expect(vm.invalidErrandsNote, isTrue);
      expect(vm.errandsNoteController.text, '  Pick  ');
      await vm.placeNewOrder(manageLoading: false);
      expect(request.submittedParams, isNull);

      vm.errandsNoteController.text = '  Dalaw  ';
      expect(vm.invalidErrandsNote, isFalse);
      vm.errandsNoteController.text = 'First\nSecond\nThird\nFourth';
      await vm.placeNewOrder(manageLoading: false);
      expect(request.submittedParams, isNull);

      vm.errandsNoteController.text = '  Pick up the parcel.\nAsk for Ana.  ';
      expect(vm.invalidErrandsNote, isFalse);
      final submission = vm.placeNewOrder(manageLoading: false);
      expect(vm.submittingErrands, isTrue);
      request.delayedOrder = Completer<Order?>();
      expect(request.submittedParams, containsPair('has_luggage', true));
      expect(request.submittedParams, containsPair('quantity', 1));
      expect(request.submittedParams,
          containsPair('note', 'Pick up the parcel.\nAsk for Ana.'));
      expect(request.submittedParams,
          containsPair('sub_total', partner ? 104 : 100));
      expect(vm.displayedPreBookingFare, baseFare + 35);

      request.currentOrder = Order(
        id: 123,
        code: 'SYNTHETIC',
        status: 'pending',
        total: 128,
        taxiOrder: TaxiOrder(luggageFee: 28),
      );
      request.booking.complete(ApiResponse(
        code: 200,
        message: 'Success',
        body: const {
          'order': {'id': 123}
        },
      ));
      await Future<void>.delayed(Duration.zero);
      const submittedNote = 'Pick up the parcel.\nAsk for Ana.';
      expect(vm.errandsNoteController.text.trim(), submittedNote);
      request.delayedOrder!.complete(request.currentOrder);
      await submission;
      request.delayedOrder = null;
      expect(vm.submittingErrands, isFalse);
      expect(vm.activeErrandsNote, submittedNote);
      expect(vm.displayedPendingDriverOngoingOrderFare, 128);
      expect(vm.errandsNoteController.text, isEmpty);
      request.currentOrder!
        ..driverId = 42
        ..note = 'Server instructions';
      await vm.getOngoingOrder();
      expect(vm.activeErrandsNote, 'Server instructions');
      for (final status in ['preparing', 'ready', 'enroute', 'ongoing']) {
        request.currentOrder!.status = status;
        await vm.getOngoingOrder();
        expect(vm.activeErrandsNote, 'Server instructions', reason: status);
      }
      request.currentOrder = Order(id: 456, status: 'pending');
      await vm.getOngoingOrder();
      expect(vm.activeErrandsNote, isNull);
      vm.selectErrandsBooking(false);
      expect(vm.displayedPreBookingFare, baseFare);
    });
  }

  test('Errands applies percentage coupons to the estimated gross fare', () {
    final previousUser = AuthService.currentUser;
    final previousSettings = AppStrings.homeSettingsObject;
    AuthService.currentUser = User(name: 'Test', isProvider: false);
    AppStrings.homeSettingsObject = {};
    final vm = HomeViewModel()
      ..selectedVehicle = VehicleType(total: 100)
      ..appliedCoupon = const Coupon(
        percentage: 1,
        discount: 10,
        minOrderAmount: 120,
      );
    addTearDown(() {
      vm.dispose();
      AuthService.currentUser = previousUser;
      AppStrings.homeSettingsObject = previousSettings;
    });
    vm.selectErrandsBooking(true);
    expect(vm.displayedPreBookingFare, 117);
    expect(vm.usesEstimatedErrandsFee, isTrue);
  });

  test('booking HTTP request preserves the luggage JSON boolean', () async {
    final request = TaxiRequest();
    addTearDown(() => request.dio.close(force: true));
    request.dio.interceptors.add(InterceptorsWrapper(
      onRequest: (options, handler) {
        expect(options.uri.path, endsWith(Api.bookingSubmit));
        expect(options.data['has_luggage'], isFalse);
        expect(options.data['quantity'], 0);
        handler.resolve(Response(requestOptions: options, statusCode: 200));
      },
    ));
    await request.placeNewOrderRequest(
      params: {'has_luggage': false, 'quantity': 0},
    );
  });

  test('parses a valid current booking', () async {
    final request = _CurrentOrderRequest(200, {
      'order': {'id': 123, 'code': 'SYNTHETIC', 'status': 'preparing'},
    });
    final order = await request.ongoingOrderRequest();
    expect(order?.id, 123);
    expect(order?.status, 'preparing');
  });

  for (final status in [200, 500]) {
    test(
      'accepts the explicit no-booking response with HTTP $status',
      () async {
        final request = _CurrentOrderRequest(status, {'order': null});
        expect(await request.ongoingOrderRequest(), isNull);
      },
    );
  }

  final failures = [
    (500, {'message': 'Server error'}),
    (500, {'order': null, 'message': 'Server error'}),
    (503, {'message': 'Service unavailable'}),
    (408, {'message': 'Weak connection'}),
    (200, <String, dynamic>{}),
    (200, {'order': <String, dynamic>{}}),
  ];

  for (final (status, body) in failures) {
    test('keeps the active booking for HTTP $status with $body', () async {
      final order = Order(id: 123, code: 'SYNTHETIC', status: 'preparing');
      final vm = HomeViewModel()
        ..ongoingOrder = order
        ..taxiRequest = _CurrentOrderRequest(status, body);
      addTearDown(vm.dispose);

      await vm.getOngoingOrder(showSnack: true);

      expect(vm.ongoingOrder, same(order));
      expect(vm.busy(order), isFalse);
    });
  }

  test(
    'an initial request error does not report that no driver was found',
    () async {
      final vm = HomeViewModel()
        ..snackShown = false
        ..taxiRequest = _CurrentOrderRequest(500, {'message': 'Server error'});
      addTearDown(vm.dispose);

      await vm.getOngoingOrder(showSnack: true);

      expect(vm.ongoingOrder, isNull);
      expect(vm.snackShown, isFalse);
      expect(vm.busy(null), isFalse);
    },
  );

  test(
    'an explicitly empty response still handles a matching cancellation',
    () async {
      bookingId = 123;
      final vm = HomeViewModel()
        ..ongoingOrder = Order(id: 123, code: 'SYNTHETIC', status: 'preparing')
        ..taxiRequest = _CurrentOrderRequest(
          500,
          {'order': null},
          lastOrder: Order(
            id: 123,
            code: 'SYNTHETIC',
            status: 'cancelled',
            reason: 'rebook',
          ),
        );
      addTearDown(vm.dispose);

      await vm.getOngoingOrder();

      expect(vm.ongoingOrder, isNull);
      expect(bookingId, 0);
    },
  );

  test(
    'an explicitly empty response still restores a matching receipt',
    () async {
      final receipt = Order(
        id: 123,
        code: 'SYNTHETIC',
        status: 'delivered',
        total: 150,
        paymentMethodId: 1,
        taxiOrder: TaxiOrder(
          pickupAddress: 'Synthetic pickup',
          dropoffAddress: 'Synthetic drop-off',
        ),
      );
      bookingId = 123;
      final vm = HomeViewModel()
        ..ongoingOrder = Order(id: 123, code: 'SYNTHETIC', status: 'enroute')
        ..taxiRequest = _CurrentOrderRequest(
            500,
            {
              'order': null,
            },
            lastOrder: receipt);
      addTearDown(vm.dispose);

      await vm.getOngoingOrder();

      expect(vm.ongoingOrder, same(receipt));
      expect(vm.deliveredReceiptOrder, same(receipt));
    },
  );

  test('End Trip waits for the matching final fare from the backend', () async {
    bookingId = 123;
    final ongoing = Order(
      id: 123,
      code: 'SYNTHETIC',
      status: 'enroute',
      total: 120,
      paymentMethodId: 1,
      taxiOrder: TaxiOrder(
        pickupAddress: 'Synthetic pickup',
        dropoffAddress: 'Synthetic drop-off',
      ),
    );
    Order completedOrder(int id) => Order(
          id: id,
          code: 'SYNTHETIC',
          status: 'delivered',
          total: 150,
          paymentMethodId: 1,
          taxiOrder: ongoing.taxiOrder,
        );
    final vm = HomeViewModel()..ongoingOrder = ongoing;
    addTearDown(vm.dispose);

    for (final lastOrder in [ongoing, completedOrder(456)]) {
      vm.taxiRequest =
          _CurrentOrderRequest(200, {'order': null}, lastOrder: lastOrder);
      await vm.getOngoingOrder(signalReason: 'completed_status_detected');
      expect(vm.ongoingOrder, same(ongoing));
      expect(vm.shouldShowCompletedReceiptOverlay, isFalse);
    }

    final receipt = completedOrder(123);
    vm.taxiRequest =
        _CurrentOrderRequest(200, {'order': null}, lastOrder: receipt);
    await vm.getOngoingOrder(signalReason: 'completed_status_detected_delayed');

    expect(vm.completedReceiptOrder, same(receipt));
    expect(vm.shouldShowCompletedReceiptOverlay, isTrue);
    expect(vm.displayedCompletedReceiptFare, 150);
  });

  for (final isPartner in [false, true]) {
    test(
        'Home keeps the submitted fare until the driver is confirmed '
        '(partner: $isPartner)', () async {
      final savedUser = AuthService.currentUser;
      AuthService.currentUser = User(id: 7, isProvider: isPartner);
      addTearDown(() => AuthService.currentUser = savedUser);
      final request = _BookingSubmissionRequest();
      final vm = _BookingFareHomeViewModel()
        ..selectedVehicle = VehicleType(total: 100, partnerFee: 20)
        ..totalAmountNotifier.value = 150
        ..taxiRequest = request;
      addTearDown(vm.dispose);

      if (isPartner) vm.selectBookingService(ServiceOption.eatOut);
      final submission = vm.placeNewOrder(manageLoading: false);
      expect(request.submittedParams,
          containsPair('booking_service', isPartner ? 'eat_out' : 'express'));
      expect(request.submittedParams, containsPair('has_luggage', false));
      vm.totalAmountNotifier.value = 120;
      expect(vm.displayedPreBookingFare, 150);

      Order order(int id, double total, {int? driverId}) => Order(
            id: id,
            code: 'SYNTHETIC-$id',
            status: 'pending',
            total: total,
            driverId: driverId,
            taxiOrder: TaxiOrder(partnerFee: isPartner ? 20 : null),
          );
      request.currentOrder = order(123, 120);
      request.booking.complete(ApiResponse(
        code: 200,
        message: 'Submitted',
        body: {
          'order': {'id': 123}
        },
      ));
      await submission;
      expect(vm.displayedPendingDriverOngoingOrderFare, 150);
      expect(vm.ongoingOrder?.total, 120);

      request.currentOrder = order(123, 140, driverId: 42);
      await vm.getOngoingOrder();
      expect(vm.displayedPendingDriverOngoingOrderFare, 140);

      request.currentOrder = order(124, 110);
      await vm.getOngoingOrder();
      expect(vm.displayedPendingDriverOngoingOrderFare, 110);
    });
  }
}
