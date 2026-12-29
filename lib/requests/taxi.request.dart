// ignore_for_file: depend_on_referenced_packages

import 'package:pwa/services/booking_diagnostics.dart';
import 'package:dio/dio.dart';
import 'package:pwa/utils/data.dart';
import 'package:pwa/constants/api.dart';
import 'package:pwa/models/order.model.dart';
import 'package:pwa/models/driver.model.dart';
import 'package:pwa/models/address.model.dart';
import 'package:pwa/models/coupon.model.dart';
import 'package:pwa/models/vehicle.model.dart';
import 'package:pwa/services/auth.service.dart';
import 'package:pwa/services/http.service.dart';
import 'package:pwa/models/vehicle_type.model.dart';
import 'package:pwa/models/api_response.model.dart';
import 'package:pwa/models/available_driver.model.dart';

class TaxiRequest extends HttpService {
  Future<ApiResponse> locationAvailableRequest(
    double latitude,
    double longitude,
  ) async {
    try {
      final apiResult = await get(
        Api.bookingAvailability,
        queryParameters: {
          "latitude": latitude,
          "longitude": longitude,
        },
      );
      return ApiResponse.fromResponse(apiResult);
    } catch (e) {
      throw e.toString();
    }
  }

  Future<ApiResponse> syncDriverLocationRequest() async {
    if (AuthService.isLoggedIn()) {
      orderDriver = orderDriver + 1;
      try {
        final apiResult = await get(
          Api.bookingDriver,
        );
        final apiResponse = ApiResponse.fromResponse(apiResult);
        if (apiResponse.allGood) {}
        return apiResponse;
      } catch (e) {
        throw e.toString();
      }
    } else {
      if (globalTimer != null) {
        tempTimerDebug(
          "home.global_driver_sync",
          "cancel_unauthenticated",
          details: {
            "instanceId": tempTimerInstanceId(globalTimer),
            "source": "taxi.syncDriverLocationRequest",
          },
        );
      }
      globalTimer?.cancel();
      globalTimer = null;
      throw "!AuthService.isLoggedIn()";
    }
  }

  Future<Order?> ongoingOrderRequest() async {
    int? observation;
    bookingProbe((p) => observation = p.start(TracePoint.currentRequest));
    final diagnosticsActor = AuthService.currentUser?.id;
    final apiResult = await get(
      Api.bookingCurrent,
      includeHeaders: true,
    );
    bookingProbe(
      (p) => p.finish(
        observation,
        localFailure: apiResult.extra['bookingFailure']?.toString(),
        http: apiResult.statusCode,
        body: apiResult.data,
      ),
    );
    final apiResponse = ApiResponse.fromResponse(apiResult);
    final body = apiResponse.body;
    final emptyLegacy = apiResponse.code == 500 && body is Map &&
        body.length == 1 && body.containsKey('order') && body['order'] == null;
    if (!apiResponse.allGood && !emptyLegacy) {
      BookingDiagnostics.instance.log(
        BookingEvent.apiError,
        http: apiResult.extra['bookingFailure'] == null ? apiResult.statusCode : null,
        actor: diagnosticsActor,
        reason: BookingReason.request,
      );
    }
    if (body is Map<String, dynamic> && body.containsKey("order")) {
      final orderData = body["order"];
      if (apiResponse.allGood) {
        if (orderData == null) {
          return null;
        }
        if (orderData is Map<String, dynamic>) {
          final order = Order.fromJson(orderData);
          if (order.id != null && (order.code?.trim().isNotEmpty ?? false)) {
            return order;
          }
        }
      }
      // The legacy endpoint uses this exact HTTP 500 response for no booking.
      if (apiResponse.code == 500 && body.length == 1 && orderData == null) {
        return null;
      }
    }
    throw apiResponse.allGood
        ? "Invalid ongoing booking response."
        : apiResponse.message;
  }

  Future<Order?> lastOrderRequest() async {
    try {
      final apiResult = await get(
        Api.bookingLast,
      );
      final apiResponse = ApiResponse.fromResponse(apiResult);
      final orderData = apiResponse.body["order"];
      final parsedOrder = orderData == null ? null : Order.fromJson(orderData);
      if (apiResponse.allGood) {
        if (orderData == null) {
          return null;
        }
        return parsedOrder;
      }
      if (apiResponse.code == 500) {
        return null;
      }
      throw apiResponse.message;
    } catch (e) {
      throw e.toString();
    }
  }

  Future<ApiResponse> syncLocationRequest({
    required double lat,
    required double lng,
    required bool isMocked,
    required double earthDistance,
  }) async {
    try {
      final apiResult = await get(
        Api.bookingLocation,
        queryParameters: {
          "lat": lat,
          "lng": lng,
          "is_mocked": isMocked,
          "earth_distance": earthDistance,
        },
      );
      return ApiResponse.fromResponse(apiResult);
    } catch (e) {
      throw e.toString();
    }
  }

  Future<List<VehicleType>> vehicleTypesRequest() async {
    try {
      final apiResult = await get(
        Api.bookingVehicles,
      );
      final apiResponse = ApiResponse.fromResponse(apiResult);
      if (apiResponse.allGood) {
        return (apiResponse.body as List<dynamic>)
            .map((object) => VehicleType.fromJson(object))
            .toList();
      } else {
        throw apiResponse.message;
      }
    } catch (e) {
      throw e.toString();
    }
  }

  Future<List<VehicleType>> vehicleTypesPricingRequest(
    Address pickup,
    Address dropoff,
  ) async {
    try {
      final apiResult = await get(
        Api.bookingPricing,
        queryParameters: {
          "type": "ride",
          "pickup":
              "${pickup.coordinates.latitude},${pickup.coordinates.longitude}",
          "dropoff":
              "${dropoff.coordinates.latitude},${dropoff.coordinates.longitude}",
          "country_code": "PH",
          "is_pick_and_drop": false,
        },
      );
      final apiResponse = ApiResponse.fromResponse(apiResult);
      if (apiResponse.allGood) {
        return (apiResponse.body as List)
            .map((object) => VehicleType.fromJson(object))
            .toList();
      } else {
        throw apiResponse.message;
      }
    } catch (e) {
      throw e.toString();
    }
  }

  Future<Coupon> coupon(String code, {required CouponTrip trip}) async {
    if (!trip.isUsable) {
      throw const CouponCheckException(
          'Please confirm your pickup and drop-off.');
    }
    final result = await get(
      "${Api.coupons}/${Uri.encodeComponent(code.trim())}",
      queryParameters: trip.query,
    ).timeout(const Duration(seconds: 20),
        onTimeout: () => throw const CouponCheckException(
            'Promo check timed out. Please retry.'));
    final response = ApiResponse.fromResponse(result);
    final body = response.body;
    if (!response.allGood) {
      throw CouponCheckException(response.message,
          status: response.code,
          errorCode: body is Map ? body['error_code']?.toString() : null,
          areas: CouponArea.fromList(body is Map ? body['areas'] : null));
    }
    if (body is! Map<String, dynamic> ||
        body['code']?.toString().trim().toUpperCase() !=
            code.trim().toUpperCase() ||
        double.tryParse('${body['discount']}')?.isFinite != true) {
      throw const CouponCheckException(
          'Could not verify this promo. Please retry.');
    }
    final coupon = Coupon.fromJson(body);
    if (coupon.areaValid == false ||
        ((coupon.areaRestricted == true ||
                coupon.couponAreaIds.isNotEmpty ||
                coupon.areas.isNotEmpty) &&
            coupon.areaValid != true)) {
      throw CouponCheckException(coupon.areaMessage ??
          'Could not verify this promo for your route. Please retry.');
    }
    return coupon;
  }

  Future<ApiResponse> placeNewOrderRequest({
    required Map<String, dynamic> params,
  }) async {
    int? observation;
    bookingProbe((p) => observation = p.start(TracePoint.submitStart));
    final diagnosticsActor = AuthService.currentUser?.id;
    try {
      final apiResult = await post(
        Api.bookingSubmit,
        params,
        jsonBooleanFields: const {'has_luggage'},
      );
    bookingProbe(
      (p) => p.finish(
        observation,
        http: apiResult.statusCode,
        body: apiResult.data,
      ),
    );
      BookingDiagnostics.instance.log(
        BookingEvent.submitResponse,
        http: apiResult.statusCode,
        actor: diagnosticsActor,
      );
      final apiResponse = ApiResponse.fromResponse(apiResult);
      return apiResponse;
    } catch (e) {
      bookingProbe((p) => p.finish(observation, error: e));
      throw e.toString();
    }
  }

  Future<Driver> getDriverInfo(int? id) async {
    try {
      final apiResult = await get(
        "${Api.bookingDriverInfo}/$id",
      );
      final apiResponse = ApiResponse.fromResponse(apiResult);
      if (apiResponse.allGood) {
        final driver = Driver.fromJson(apiResponse.body["driver"]);
        driver.vehicle = Vehicle.fromJson(apiResponse.body["vehicle"]);
        return driver;
      } else {
        throw apiResponse.message;
      }
    } catch (e) {
      throw e.toString();
    }
  }

  Future<AvailableDriver?> findAvailableDriver({
    required Address? pickup,
    required Address? dropoff,
    required int vehicleTypeId,
    required List<VehicleType> types,
  }) async {
    int? observation;
    bookingProbe((p) => observation = p.start(TracePoint.searchStart));
    Map<String, dynamic>? queryParameters;
    final endpoint = "/vehicle/$vehicleTypeId/find_available";
    try {
      if (pickup == null) {
        availableDriver = null;
        otherVehicleOpen = false;
        availableVehicles = [];
        throw "There was a problem with your pickup address";
      } else if (dropoff == null) {
        availableDriver = null;
        otherVehicleOpen = false;
        availableVehicles = [];
        throw "There was a problem with your dropoff location";
      } else {
        queryParameters = {
          "type": "ride",
          "pickup":
              "${pickup.coordinates.latitude},${pickup.coordinates.longitude}",
          "dropoff":
              "${dropoff.coordinates.latitude},${dropoff.coordinates.longitude}",
        };
        final apiResult = await get(
          endpoint,
          queryParameters: queryParameters,
        );
    bookingProbe(
      (p) => p.finish(
        observation,
        http: apiResult.statusCode,
        body: apiResult.data,
      ),
    );
        final apiResponse = ApiResponse.fromResponse(
          apiResult,
        );
        if (apiResponse.allGood) {
          availableVehicles = [];
          otherVehicleOpen = false;
          availableDriver = AvailableDriver.fromJson(
            apiResponse.body,
          );
          bookingProbe(
            (p) => p.emit(
              TracePoint.driverFound,
              target: availableDriver?.driver?.id,
            ),
          );
          return availableDriver;
        } else {
          // availableDriver = null;
          // otherVehicleOpen = false;
          // availableVehicles = [];
          // for (VehicleType type in types) {
          //   if (type.id != vehicleTypeId) {
          //     try {
          //       final apiResult = await get(
          //         "/vehicle/${type.id}/find_available",
          //         queryParameters: {
          //           "type": "ride",
          //           "pickup": "${pickup.coordinates.latitude},"
          //               "${pickup.coordinates.longitude}",
          //           "dropoff": "${dropoff.coordinates.latitude},"
          //               "${dropoff.coordinates.longitude}",
          //         },
          //       );
          //       final apiResponse = ApiResponse.fromResponse(apiResult);
          //       if (apiResponse.allGood) {
          //         availableVehicles.add(type);
          //       }
          //     } catch (e) {
          //       throw e.toString();
          //     }
          //   }
          // }
          // if (availableVehicles.isEmpty) {
          //   otherVehicleOpen = false;
          // } else {
          bookingProbe((p) => p.emit(TracePoint.noMatchingDriver));
          otherVehicleOpen = true;
          return null;
          // }
        }
      }
    } catch (e) {
      bookingProbe((p) => p.finish(observation, error: e));
      availableDriver = null;
      availableVehicles = [];
      otherVehicleOpen = false;
    }
    return null;
  }

  Future<ApiResponse> cancelOrderRequest({
    required int id,
    required bool rebook,
    required String reason,
  }) async {
    int? observation;
    bookingProbe((p) => observation = p.start(TracePoint.cancelStart, id: id));
    final diagnosticsActor = AuthService.currentUser?.id;
    try {
      final apiResult = await get(
        "${Api.bookingCancel}/$id?rebook=${rebook ? 1 : 0}",
        queryParameters: {
          "reason": reason,
        },
      );
      bookingProbe(
        (p) => p.finish(
          observation,
          http: apiResult.statusCode,
          body: apiResult.data,
          id: id,
        ),
      );
      BookingDiagnostics.instance.log(
        BookingEvent.cancelResponse,
        id: id,
        http: apiResult.statusCode,
        actor: diagnosticsActor,
      );
      return ApiResponse.fromResponse(apiResult);
    } catch (e) {
      bookingProbe((p) => p.finish(observation, error: e, id: id));
      throw e.toString();
    }
  }

  Future<ApiResponse> passOrderRequest({
    required int id,
    required int targetDriverId,
    String? reason,
  }) async {
    int? observation;
    bookingProbe(
      (p) => observation = p.start(
        TracePoint.rebookStart,
        id: id,
        target: targetDriverId,
      ),
    );
    final diagnosticsActor = AuthService.currentUser?.id;
    try {
      final apiResult = await post(
        "${Api.baseUrl}/booking/order/$id/pass",
        {
          "target_driver_id": targetDriverId,
          "reason": reason ?? "pass",
        },
      );
      bookingProbe(
        (p) => p.finish(
          observation,
          http: apiResult.statusCode,
          body: apiResult.data,
          id: id,
        ),
      );
      BookingDiagnostics.instance.log(
        BookingEvent.passResponse,
        id: id,
        http: apiResult.statusCode,
        actor: diagnosticsActor,
      );
      return ApiResponse.fromResponse(apiResult);
    } catch (e) {
      bookingProbe((p) => p.finish(observation, error: e, id: id));
      throw "$e";
    }
  }

  Future<ApiResponse> rateDriverRequest({
    required int? orderId,
    required int? driverId,
    required double? rating,
    required String? review,
  }) async {
    try {
      final apiResult = await post(
        Api.bookingRating,
        {
          "rating": rating,
          "review": review,
          "order_id": orderId,
          "driver_id": driverId,
        },
      );
      return ApiResponse.fromResponse(apiResult);
    } catch (e) {
      throw e.toString();
    }
  }

  Future<ApiResponse> reportDriverRequest({
    required String? message,
    required int? orderId,
  }) async {
    dynamic body = {
      "message": message,
      "order_id": orderId,
    };
    try {
      FormData formData = FormData.fromMap(body);
      final apiResult = await postCustomFiles(
        Api.bookingReport,
        null,
        formData: formData,
      );
      return ApiResponse.fromResponse(apiResult);
    } catch (e) {
      throw e.toString();
    }
  }
}
