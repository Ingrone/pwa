import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' hide Response;
import 'package:pwa/constants/strings.dart';
import 'package:pwa/models/address.model.dart';
import 'package:pwa/models/api_response.model.dart';
import 'package:pwa/models/available_driver.model.dart';
import 'package:pwa/models/coordinates.model.dart';
import 'package:pwa/models/driver.model.dart';
import 'package:pwa/models/load.model.dart';
import 'package:pwa/models/user.model.dart';
import 'package:pwa/models/vehicle_type.model.dart';
import 'package:pwa/requests/load.request.dart';
import 'package:pwa/requests/taxi.request.dart';
import 'package:pwa/services/auth.service.dart';
import 'package:pwa/services/geocoder.service.dart';
import 'package:pwa/utils/data.dart';
import 'package:pwa/view_models/home.vm.dart';
import 'package:pwa/view_models/load.vm.dart';
import 'package:shared_preferences/shared_preferences.dart';

final sm = Address(coordinates: Coordinates(9.7434, 118.7400));
final north = Address(coordinates: Coordinates(9.7805, 118.7505));
final south = Address(coordinates: Coordinates(9.7392, 118.7353));
Map<String, dynamic> valid([String code = 'TESTSM']) => {
      'code': code,
      'is_active': 1,
      'use_left': 1,
      'discount': 20,
      'percentage': 1,
      'area_restricted': true,
      'area_valid': true,
      'area_message': 'Applied: valid for trips to or from SM.',
      'coupon_area_ids': [1, 2],
      'areas': [
        {'id': 1, 'name': 'SM'},
        {'id': 2, 'name': 'Mall'}
      ],
    };

class _Geo extends Fake implements GeocoderService {
  @override
  Future<List<Address>> findAddressesFromCoordinates(
          Coordinates coordinates) async =>
      [north];
}

class _Requests extends TaxiRequest {
  int status = 200;
  Map<String, dynamic> body = valid();
  double fare = 100;
  int? submitted;
  Completer<void>? bookingResponse;
  int driverSearches = 0;
  Completer<AvailableDriver?>? searchResult;
  double? submittedFare;

  @override
  Future<AvailableDriver?> findAvailableDriver({
    required Address? pickup,
    required Address? dropoff,
    required int vehicleTypeId,
    required List<VehicleType> types,
  }) async {
    driverSearches++;
    return searchResult?.future;
  }

  @override
  Future<Response> get(String url,
      {Map<String, dynamic>? queryParameters,
      bool includeHeaders = true}) async {
    return Response(
        requestOptions: RequestOptions(path: url),
        statusCode: status,
        data: body);
  }

  @override
  Future<ApiResponse> locationAvailableRequest(
          double latitude, double longitude) async =>
      ApiResponse(code: 200, message: 'OK');

  @override
  Future<List<VehicleType>> vehicleTypesPricingRequest(
      Address pickup, Address dropoff) async {
    return [VehicleType(id: 1, total: fare, kmDistance: 3, partnerFee: 0)];
  }

  @override
  Future<ApiResponse> placeNewOrderRequest(
      {required Map<String, dynamic> params}) async {
    submitted = params['payment_method_id'];
    submittedFare = params['total'];
    await bookingResponse?.future;
    return ApiResponse(
        code: 400,
        message: 'Expired',
        errors: ['Expired'],
        body: {'error_code': 'coupon_expired'});
  }
}

void main() {
  const insufficientLoadMessage =
      'Insufficient TODA Load. Please buy load or select Cash.';
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});
  late HomeViewModel vm;
  late _Requests api;
  setUp(() {
    AuthService.currentUser = User(id: 7, name: 'Client', isProvider: false);
    publishBalance(beginBalanceRequest(), Load(balance: 100));
    pickupAddress = sm;
    dropoffAddress = north;
    locUnavailable = false;
    api = _Requests();
    vm = HomeViewModel()
      ..taxiRequest = api
      ..selectedVehicle = VehicleType(id: 1, total: 100, kmDistance: 3);
  });
  tearDown(() {
    availableDriver = null;
    vm.dispose();
    api.dio.close(force: true);
    AuthService.currentUser = null;
    pickupAddress = dropoffAddress = null;
  });

  Future<void> route(Address a, Address b) =>
      vm.previewSelectedRouteOnHome(pickup: a, dropoff: b);
  test('exact balance selects Load and submits 8', () async {
    await route(sm, north);
    expect(vm.paymentId, 8);
    await vm.placeNewOrder(manageLoading: false);
    expect(api.submitted, 8);
  });
  test('manual Cash resets for new pickup and new dropoff', () async {
    await route(sm, north);
    vm.applyPaymentMethodSelection(1);
    expect(vm.paymentId, 1);
    await route(south, north);
    expect(vm.paymentId, 8);
    vm.applyPaymentMethodSelection(1);
    await route(south, sm);
    expect(vm.paymentId, 8);
  });
  test('reversed route, higher and lower quotes', () async {
    await route(sm, north);
    api.fare = 100.01;
    await route(north, sm);
    expect(vm.paymentId, 1);
    api.fare = 65;
    await route(sm, north);
    expect(vm.paymentId, 8);
  });
  test('Errands counts fee and accepts exact balance', () async {
    AppStrings.homeSettingsObject = {'hasLuggageFee': 30};
    vm.selectErrandsBooking(true);
    await route(sm, north);
    expect(vm.paymentId, 1);
    publishBalance(beginBalanceRequest(), Load(balance: 130));
    await route(sm, south);
    expect(vm.paymentId, 8);
  });
  test('promo and revalidation results adjust method', () async {
    publishBalance(beginBalanceRequest(), Load(balance: 80));
    await route(sm, north);
    expect(vm.paymentId, 1);
    await vm.applyPromoCode('TESTSM');
    expect(vm.paymentId, 8);
    await route(south, sm);
    expect(vm.paymentId, 8);
    api.status = 400;
    api.body = {'message': 'outside'};
    await route(south, north);
    expect(vm.paymentId, 1);
  });
  test('partner payment is exempt in both directions', () async {
    AuthService.currentUser = User(id: 9, name: 'Partner', isProvider: true);
    await route(sm, north);
    expect(vm.paymentId, 1);
    vm.paymentId = 8;
    publishBalance(beginBalanceRequest(), Load(balance: 0));
    await route(south, north);
    expect(vm.paymentId, 8);
  });
  test('late balance updates selection in both directions', () async {
    clearLoadBalance();
    await route(sm, north);
    expect(vm.paymentId, 1);
    publishBalance(beginBalanceRequest(), Load(balance: 100));
    expect(vm.paymentId, 8);
    publishBalance(beginBalanceRequest(), Load(balance: 99));
    expect(vm.paymentId, 1);
  });
  test('dropoff first, then Home GPS address selection', () async {
    pickupAddress = null;
    dropoffAddress = sm;
    vm.selectedVehicle = null;
    vm.geocoderService = _Geo();

    await vm.seedPickupFromLatLng(north.latLng);
    expect(pickupAddress!.coordinates.latitude, north.coordinates.latitude);
    expect(vm.paymentId, 8);
  });
  test('camera pickup prices the trip and releases the map lock', () async {
    pickupAddress = null;
    vm.selectedVehicle = null;
    vm.geocoderService = _Geo();
    final done = Completer<void>();
    await vm.mapCameraMove('pickup', sm.latLng,
        debounceDuration: Duration.zero, completion: done);
    await done.future;
    expect(vm.isMapInteractionLocked, isFalse);
    expect(vm.paymentId, 8);
  });
  Future<void> showHome(WidgetTester tester) async {
    await tester.pumpWidget(const GetMaterialApp(home: Scaffold()));
    addTearDown(() => Get.reset());
  }

  Future<void> openDistantOffer(WidgetTester tester) async {
    await showHome(tester);
    publishBalance(beginBalanceRequest(), Load(balance: 110));
    await route(sm, north);
    api.searchResult = Completer<AvailableDriver?>();
    final search = vm.processNewOrder();
    await tester.pump();
    api.searchResult!.complete(AvailableDriver(
      driver: Driver(id: 4),
      kmDistance: 3,
      pickupKm: 5,
      pickupChargeFee: 20,
    ));
    await search;
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 11));
    expect(find.text('Driver is Distant'), findsOneWidget);
    expect(find.text(insufficientLoadMessage), findsNothing);
    expect(find.text('Pay Cash'), findsNothing);
    expect(find.text('Accept'), findsOneWidget);
    expect(find.text('Cancel'), findsOneWidget);
    expect(vm.paymentId, 8);
    expect(api.submitted, isNull);
  }

  testWidgets(
      'Accept shows a snackbar and keeps the offer open when Load is short',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await openDistantOffer(tester);
    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    await tester.tap(find.text('Accept'));
    await tester.pumpAndSettle();
    expect(
        find.descendant(
            of: find.byType(SnackBar),
            matching: find.text(insufficientLoadMessage)),
        findsOneWidget);
    expect(find.text('Driver is Distant'), findsOneWidget);
    expect(api.driverSearches, 1);
    expect(api.submitted, isNull);
    expect(vm.paymentId, 8);
    expect(vm.displayedPreBookingFare, 100);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Driver is Distant'), findsNothing);
    expect(vm.paymentId, 8);
    expect(api.submitted, isNull);
  });

  testWidgets('Accept checks the latest Load balance including pickup fee',
      (tester) async {
    await openDistantOffer(tester);
    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    publishBalance(beginBalanceRequest(), Load(balance: 120));
    api.bookingResponse = Completer<void>();
    await tester.tap(find.text('Accept'));
    await tester.pump();
    expect(api.driverSearches, 1);
    expect(api.submitted, 8);
    expect(api.submittedFare, 120);
    api.bookingResponse!.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('Accept submits Load when balance exactly covers pickup fee',
      (tester) async {
    await showHome(tester);
    publishBalance(beginBalanceRequest(), Load(balance: 120));
    await route(sm, north);
    availableDriver = AvailableDriver(pickupChargeFee: 20);
    api.bookingResponse = Completer<void>();
    final acceptance = vm.acceptDistantDriverForNewBooking(8);
    await tester.pump();
    api.bookingResponse!.complete();
    await acceptance;
    await tester.pumpAndSettle();
    expect(vm.displayedPreBookingFare, 120);
    expect(api.submitted, 8);
  });
  testWidgets('manual Load below fare stops Book before driver search',
      (tester) async {
    await showHome(tester);
    api.fare = 1650;
    publishBalance(beginBalanceRequest(), Load(balance: 420));
    await route(sm, north);
    vm.applyPaymentMethodSelection(8);
    await vm.processNewOrder();
    await tester.pump();
    expect(find.text(insufficientLoadMessage), findsOneWidget);
    expect(Get.isDialogOpen, isNot(true));
    expect(api.driverSearches, 0);
    expect(api.submitted, isNull);
    expect(vm.paymentId, 8);
  });
  testWidgets('Accept blocks excess pickup fee without changing the quote',
      (tester) async {
    await showHome(tester);
    await route(sm, north);
    availableDriver = AvailableDriver(pickupChargeFee: 20);
    await vm.acceptDistantDriverForNewBooking(8);
    await tester.pump();
    expect(find.text(insufficientLoadMessage), findsOneWidget);
    expect(vm.displayedPreBookingFare, 100);
    expect(vm.paymentId, 8);
    expect(api.submitted, isNull);
  });
  test('manual Load rechecks balance on submission and allows explicit Cash',
      () async {
    await route(sm, north);
    vm.applyPaymentMethodSelection(8);
    publishBalance(beginBalanceRequest(), Load(balance: 5));
    await vm.placeNewOrder(manageLoading: false);
    expect(api.submitted, isNull);
    vm.applyPaymentMethodSelection(1);
    await vm.placeNewOrder(manageLoading: false);
    expect(api.submitted, 1);
  });
  test(
      'Accept cannot submit Cash if automatic Load changes while dialog is open',
      () async {
    await route(sm, north);
    availableDriver = AvailableDriver(pickupChargeFee: 20);
    publishBalance(beginBalanceRequest(), Load(balance: 5));
    expect(vm.paymentId, 1);
    await vm.acceptDistantDriverForNewBooking(8);
    expect(api.submitted, isNull);
  });
  test('Errands Accept includes pickup and luggage fees for manual Load',
      () async {
    AppStrings.homeSettingsObject = {'hasLuggageFee': 30};
    vm.selectErrandsBooking(true);
    vm.errandsNoteController.text = 'Pakihatid po ng damit';
    publishBalance(beginBalanceRequest(), Load(balance: 149));
    await route(sm, north);
    vm.applyPaymentMethodSelection(8);
    availableDriver = AvailableDriver(pickupChargeFee: 20);
    await vm.acceptDistantDriverForNewBooking(8);
    expect(api.submitted, isNull);
    expect(vm.displayedPreBookingFare, 130);
  });
  test('refreshing the same route keeps manual Cash', () async {
    await route(sm, north);
    vm.applyPaymentMethodSelection(1);
    vm.syncAutomaticPaymentMethodForCurrentBooking();
    vm.clearGMapDetails();
    await route(sm, north);
    expect(vm.paymentId, 1);
  });
  test('background user sync keeps manual Load', () async {
    await route(sm, north);
    vm.applyPaymentMethodSelection(1);
    vm.applyPaymentMethodSelection(8);
    expect(vm.paymentId, 8);
    vm.syncProviderPaymentMode();
    expect(vm.paymentId, 8);
  });
  testWidgets('old balance after new user', (tester) async {
    final old = _Balance(), fresh = _Balance();
    final first = (LoadViewModel()..loadRequest = old).getLoadBalance();
    AuthService.currentUser = User(id: 23, name: 'Another', isProvider: false);
    expect(gLoad, isNull);
    fresh.result.complete(Load(balance: 10));
    await (LoadViewModel()..loadRequest = fresh).getLoadBalance();
    expect(gLoad!.balance, 10);
    await tester.pumpAndSettle();
    old.result.complete(Load(balance: 200));
    await first;
    await tester.pumpAndSettle();
    expect(gLoad!.balance, 10);
    await route(sm, north);
    expect(vm.paymentId, 1);
  });
}

class _Balance extends Fake implements LoadRequest {
  final result = Completer<Load>();
  @override
  Future<Load> loadBalanceRequest() => result.future;
}
