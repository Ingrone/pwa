import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pwa/constants/api.dart';
import 'package:pwa/models/address.model.dart';
import 'package:pwa/models/api_response.model.dart';
import 'package:pwa/models/coordinates.model.dart';
import 'package:pwa/models/coupon.model.dart';
import 'package:pwa/models/user.model.dart';
import 'package:pwa/models/vehicle_type.model.dart';
import 'package:pwa/requests/taxi.request.dart';
import 'package:pwa/services/auth.service.dart';
import 'package:pwa/utils/data.dart';
import 'package:pwa/view_models/home.vm.dart';
import 'package:pwa/view_models/map.vm.dart';
import 'package:shared_preferences/shared_preferences.dart';

final sm = Address(coordinates: Coordinates(9.7434, 118.7400));
final north = Address(coordinates: Coordinates(9.7805, 118.7505));
final south = Address(coordinates: Coordinates(9.7392, 118.7353));
const trip = (
  pickupLat: 9.7434,
  pickupLng: 118.7400,
  dropoffLat: 9.7805,
  dropoffLng: 118.7505
);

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

class _Requests extends TaxiRequest {
  final calls = <Map<String, dynamic>>[];
  final paths = <String>[];
  int status = 200;
  Map<String, dynamic> body = valid();
  Completer<void>? pause;
  bool pricingFailure = false;
  int bookings = 0;

  @override
  Future<Response> get(String url,
      {Map<String, dynamic>? queryParameters,
      bool includeHeaders = true}) async {
    paths.add(url);
    calls.add(queryParameters!);
    final result = Response(
        requestOptions: RequestOptions(path: url),
        statusCode: status,
        data: body);
    final wait = pause;
    pause = null;
    if (wait != null) await wait.future;
    return result;
  }

  @override
  Future<ApiResponse> locationAvailableRequest(
          double latitude, double longitude) async =>
      ApiResponse(code: 200, message: 'OK');

  @override
  Future<List<VehicleType>> vehicleTypesPricingRequest(
      Address pickup, Address dropoff) async {
    if (pricingFailure) throw 'No quote';
    return [VehicleType(id: 1, total: 100, kmDistance: 3, partnerFee: 0)];
  }

  @override
  Future<ApiResponse> placeNewOrderRequest(
      {required Map<String, dynamic> params}) async {
    bookings++;
    return ApiResponse(
        code: 400,
        message: 'Expired',
        errors: ['Expired'],
        body: {'error_code': 'coupon_expired'});
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});
  late HomeViewModel vm;
  late _Requests api;
  setUp(() {
    AuthService.currentUser = User(id: 7, isProvider: false);
    pickupAddress = sm;
    dropoffAddress = north;
    locUnavailable = false;
    api = _Requests();
    vm = HomeViewModel()
      ..taxiRequest = api
      ..selectedVehicle = VehicleType(id: 1, total: 100, kmDistance: 3);
  });
  tearDown(() {
    vm.dispose();
    api.dio.close(force: true);
    AuthService.currentUser = null;
    pickupAddress = dropoffAddress = null;
  });

  test('sends four flat query parameters and retains area details', () async {
    final applied = await vm.applyPromoCode(' TESTSM ');
    expect(api.paths.single, '${Api.coupons}/TESTSM');
    expect(api.calls.single, {
      'pickup_lat': 9.7434,
      'pickup_lng': 118.74,
      'dropoff_lat': 9.7805,
      'dropoff_lng': 118.7505
    });
    expect(applied!.areaMessage, valid()['area_message']);
    expect(couponFromJson(couponToJson(applied)).areas.last.name, 'Mall');
    expect(vm.displayedPreBookingFare, 80);
  });

  test('Dio encodes the code as one segment and sends the exact query',
      () async {
    final request = TaxiRequest();
    addTearDown(() => request.dio.close(force: true));
    request.dio.interceptors
        .add(InterceptorsWrapper(onRequest: (options, handler) {
      expect(options.method, 'GET');
      expect(options.uri.pathSegments.last, 'TEST/SM');
      expect(options.uri.queryParameters, {
        'pickup_lat': '9.7434',
        'pickup_lng': '118.74',
        'dropoff_lat': '9.7805',
        'dropoff_lng': '118.7505',
      });
      handler.resolve(Response(
          requestOptions: options, statusCode: 200, data: valid('TEST/SM')));
    }));
    await request.coupon('TEST/SM', trip: trip);
  });

  test('Errands fixed promo preview includes luggage and discount cap',
      () async {
    vm.selectErrandsBooking(true);
    final original = vm.displayedPreBookingFare;
    api.body = {...valid(), 'percentage': 0, 'max_coupon_amount': 12};
    await vm.applyPromoCode('TESTSM');
    expect(vm.displayedPreBookingFare, original - 12);
    expect(vm.discount, 12);
    vm.clearAppliedPromo();
    expect(vm.displayedPreBookingFare, original);
  });

  test('dismissed request does not block or override the next check', () async {
    final gate = Completer<void>();
    api.pause = gate;
    var open = true;
    final first = vm.applyPromoCode('TESTSM', stillOpen: () => open);
    await expectLater(vm.applyPromoCode('TESTSM'), throwsA(anything));
    expect(api.calls.length, 1);
    open = false;
    vm.cancelDismissedPromoCheck();
    api.body = valid('SECOND');
    await vm.applyPromoCode('SECOND');
    gate.complete();
    expect(await first, isNull);
    expect(vm.appliedCoupon?.code, 'SECOND');
  });

  test('400 retains original server message, code and areas', () async {
    api.status = 400;
    api.body = {
      'message': 'Coupon outside SM.',
      'error_code': 'coupon_outside_area',
      'areas': valid()['areas']
    };
    await expectLater(
        vm.applyPromoCode('TESTSM'),
        throwsA(isA<CouponCheckException>()
            .having((e) => e.status, 'status', 400)
            .having((e) => e.message, 'message', 'Coupon outside SM.')
            .having((e) => e.errorCode, 'code', 'coupon_outside_area')
            .having((e) => e.areas.length, 'areas', 2)));
    expect(vm.appliedCoupon, isNull);
  });

  test('restricted null stays unknown, unrestricted null is usable', () async {
    api.body['area_valid'] = null;
    expect(Coupon.fromJson(api.body).areaValid, isNull);
    await expectLater(
        vm.applyPromoCode('TESTSM'), throwsA(isA<CouponCheckException>()));
    api.body = {
      'code': 'ANY',
      'is_active': 1,
      'use_left': 2,
      'percentage': 0,
      'discount': 15,
      'area_restricted': false,
      'area_valid': null
    };
    await vm.applyPromoCode('ANY');
    expect(vm.total, 85);
    await vm.previewSelectedRouteOnHome(pickup: north, dropoff: south);
    expect(api.paths.where((path) => path.endsWith('/ANY')), hasLength(2));
    expect(vm.total, 85);
  });

  test('failed API check cannot verify a new trip or account', () async {
    final gate = Completer<void>();
    api.pause = gate;
    final check = vm.applyPromoCode('TESTSM');
    AuthService.currentUser = User(id: 8, isProvider: false);
    gate.complete();
    expect(await check, isNull);
    expect(vm.appliedCoupon, isNull);
    await vm.applyPromoCode('TESTSM');
    dropoffAddress = south;
    await vm.placeNewOrder(manageLoading: false);
    expect(api.bookings, 0);
    expect(vm.appliedCoupon, isNull);
  });

  test('unchanged cancelled route can require a fresh check', () async {
    await vm.applyPromoCode('TESTSM');
    api.status = 400;
    api.body = {'message': 'Daily limit reached'};
    await vm.previewSelectedRouteOnHome(
        pickup: sm, dropoff: north, forcePromoCheck: true);
    expect(api.calls.length, 2);
    expect(vm.appliedCoupon, isNull);
    expect(vm.total, 100);
  });

  test('manual removal cancels the pending route refresh', () async {
    await vm.applyPromoCode('TESTSM');
    final gate = Completer<void>();
    api.pause = gate;
    final preview = vm.previewSelectedRouteOnHome(pickup: north, dropoff: sm);
    await Future<void>.delayed(Duration.zero);
    vm.clearAppliedPromo();
    gate.complete();
    await preview;
    expect(vm.appliedCoupon, isNull);
    expect(vm.promoRetryPending, isFalse);
    expect(vm.total, 100);
  });

  test('missing or placeholder coordinates never reach the API', () async {
    for (final point in [
      null,
      Address(coordinates: Coordinates(0, 0)),
      north
    ]) {
      pickupAddress = point;
      await expectLater(vm.applyPromoCode('TESTSM'), throwsA(anything));
    }
    expect(api.calls, isEmpty);
  });

  for (final mode in ['either', 'pickup', 'dropoff']) {
    test('$mode uses server verdict on swapped, changed and unchanged routes',
        () async {
      api.body['area_match'] = mode;
      if (mode == 'dropoff') {
        pickupAddress = north;
        dropoffAddress = sm;
      }
      await vm.applyPromoCode('TESTSM');
      final from = pickupAddress!;
      final to = dropoffAddress!;
      await vm.previewSelectedRouteOnHome(pickup: from, dropoff: to);
      expect(api.calls.length, 1);
      if (mode != 'either') {
        api.status = 400;
        api.body = {'message': 'Wrong direction'};
      } else {
        api.body['discount'] = 30;
      }
      await vm.previewSelectedRouteOnHome(pickup: to, dropoff: from);
      expect(api.calls.last['pickup_lat'], to.coordinates.latitude);
      expect(api.calls.last['dropoff_lat'], from.coordinates.latitude);
      expect(api.calls.length, 2);
      expect(vm.total, mode == 'either' ? 70 : 100);
      if (mode == 'either') {
        api.status = 400;
        api.body = {'message': 'Both outside'};
        await vm.previewSelectedRouteOnHome(pickup: north, dropoff: south);
      }
      expect(vm.appliedCoupon, isNull);
      expect(vm.promoCodeTEC.text, isEmpty);
      expect(vm.discount, 0);
      expect(vm.total, 100);
    });
  }

  test('temporary error requires retry or explicit removal before booking',
      () async {
    await vm.applyPromoCode('TESTSM');
    api.status = 503;
    api.body = {'message': 'Retry'};
    await vm.previewSelectedRouteOnHome(pickup: sm, dropoff: south);
    expect(vm.promoRetryPending, isTrue);
    expect(vm.total, 100);
    await vm.placeNewOrder(manageLoading: false);
    expect(api.bookings, 0);
    api.status = 200;
    api.body = valid();
    await vm.applyPromoCode(vm.promoCodeTEC.text);
    expect(vm.total, 80);
    await vm.placeNewOrder(manageLoading: false);
    expect(api.bookings, 1);
    expect(vm.appliedCoupon, isNull);
    expect(vm.total, 100);
  });

  test('late rejection cannot clear a newer valid route', () async {
    await vm.applyPromoCode('TESTSM');
    final gate = Completer<void>();
    api.pause = gate;
    api.status = 400;
    api.body = {'message': 'Outside'};
    final old = vm.previewSelectedRouteOnHome(pickup: north, dropoff: south);
    await Future<void>.delayed(Duration.zero);
    expect(vm.checkingPromo, isTrue);
    await vm.placeNewOrder(manageLoading: false);
    expect(api.bookings, 0);
    api.status = 200;
    api.body = valid();
    await vm.previewSelectedRouteOnHome(pickup: south, dropoff: sm);
    gate.complete();
    await old;
    expect(vm.total, 80);
    expect(vm.appliedCoupon?.code, 'TESTSM');
    expect(vm.isPreparing, isFalse);
  });

  test('closing dialog or clearing code prevents late application', () async {
    for (final clear in [true, false]) {
      final gate = Completer<void>();
      api.pause = gate;
      var open = true;
      final check = vm.applyPromoCode('TESTSM', stillOpen: () => open);
      if (clear) {
        vm.clearAppliedPromo();
      } else {
        open = false;
      }
      gate.complete();
      await check;
      expect(vm.appliedCoupon, isNull);
      expect(vm.checkingPromo, isFalse);
    }
  });

  test('STAFF is checked per route and never sent after rejection', () async {
    AuthService.currentUser = User(id: 7, isProvider: true);
    api.body = valid('STAFF');
    await vm.selectProviderStaffRiderType();
    expect(vm.total, 80);
    expect(api.calls.single, trip.query);
    api.status = 400;
    api.body = {'message': 'Staff invalid'};
    await vm.previewSelectedRouteOnHome(pickup: north, dropoff: south);
    expect(vm.providerStaffCoupon, isNull);
    expect(vm.total, 100);
    await vm.placeNewOrder(manageLoading: false);
    expect(api.calls.length, 2);
    expect(api.bookings, 0);
  });

  test('pricing failure releases preparation and discards previous quote',
      () async {
    await vm.applyPromoCode('TESTSM');
    api.pricingFailure = true;
    await vm.previewSelectedRouteOnHome(pickup: north, dropoff: south);
    expect(vm.isPreparing, isFalse);
    expect(vm.selectedVehicle, isNull);
    expect(vm.discount, 0);
  });

  test('map preview does not commit a different drop-off', () async {
    final map = MapViewModel();
    addTearDown(map.dispose);
    await map.addressSelected(south, isPickup: false);
    expect(dropoffAddress, north);
  });
}
