import "dart:convert";
import "package:pwa/utils/data.dart";
import "package:pwa/utils/functions.dart";
import "package:pwa/models/user.model.dart";
import "package:pwa/models/driver.model.dart";
import "package:pwa/models/taxi_order.model.dart";
import 'package:pwa/utils/map_types.dart' as gmaps;

Order orderFromJson(String str) => Order.fromJson(json.decode(str));

String orderToJson(Order data) => json.encode(data.toJson());

class Order {
  int? id;
  int? userId;
  int? driverId;
  int? paymentMethodId;
  String? paymentMethodSlug;
  double? tip;
  double? total;
  double? discount;
  double? subTotal;
  double? markupAmount;
  bool? includesRideCover;
  bool? includesShowerCap;
  bool? canRate;
  bool? canRateDriver;
  String? type;
  String? code;
  String? couponCode;
  String? note;
  bool? hasLuggage;
  int? quantity;
  String? status;
  String? reason;
  String? formattedDate;
  String? paymentStatus;
  String? cancelledByWho;
  String? verificationCode;
  DateTime? createdAt;
  DateTime? updatedAt;
  User? user;
  Driver? driver;
  TaxiOrder? taxiOrder;
  List<OrderStatus> statuses;

  Order({
    this.id,
    this.userId,
    this.driverId,
    this.paymentMethodId,
    this.paymentMethodSlug,
    this.tip,
    this.total,
    this.discount,
    this.subTotal,
    this.markupAmount,
    this.includesRideCover,
    this.includesShowerCap,
    this.canRate,
    this.canRateDriver,
    this.type,
    this.code,
    this.couponCode,
    this.note,
    this.hasLuggage,
    this.quantity,
    this.status,
    this.reason,
    this.formattedDate,
    this.paymentStatus,
    this.cancelledByWho,
    this.verificationCode,
    this.createdAt,
    this.updatedAt,
    this.user,
    this.driver,
    this.taxiOrder,
    this.statuses = const [],
  });

  factory Order.fromJson(Map<String, dynamic>? json) {
    try {
      if (showParseText) {}
      final paymentMethod = json?["payment_method"];
      final taxi = json?["taxi_order"];
      final luggage = json?["has_luggage"] ?? taxi?["has_luggage"];
      return Order(
        id: parseInt(json?["id"], "id"),
        userId: parseInt(json?["user_id"], "user_id"),
        driverId: parseInt(json?["driver_id"], "driver_id"),
        paymentMethodId:
            parseInt(json?["payment_method_id"], "payment_method_id"),
        paymentMethodSlug: parseString(
          paymentMethod is Map ? paymentMethod["slug"] : null, "payment_method.slug",
        ),
        tip: parseDouble(json?["tip"], "tip"),
        total: parseDouble(json?["total"], "total"),
        discount: parseDouble(json?["discount"], "discount"),
        subTotal: parseDouble(json?["sub_total"], "sub_total"),
        markupAmount: parseDouble(json?["markup_amount"], "markup_amount"),
        includesRideCover: parseBool(
          json?["includes_ride_cover"] ?? json?["taxi_order"]?["includes_ride_cover"],
          "includes_ride_cover",
        ),
        includesShowerCap: parseBool(
          json?["includes_shower_cap"] ?? json?["taxi_order"]?["includes_shower_cap"],
          "includes_shower_cap",
        ),
        canRate: parseBool(json?["can_rate"], "can_rate"),
        canRateDriver: parseBool(json?["can_rate_driver"], "can_rate_driver"),
        type: parseString(json?["type"], "type"),
        code: parseString(json?["code"], "code"),
        couponCode: parseString(json?["coupon_code"], "coupon_code"),
        note: parseString(json?["note"] ?? taxi?["note"], "note"),
        hasLuggage: switch (luggage) {
          true || 1 || "1" || "true" => true,
          false || 0 || "0" || "false" => false,
          _ => null,
        },
        quantity: parseInt(json?["quantity"] ?? taxi?["quantity"], "quantity"),
        status: parseString(json?["status"], "status"),
        reason: parseString(json?["reason"], "reason"),
        formattedDate: parseString(json?["formatted_date"], "formatted_date"),
        paymentStatus: parseString(json?["payment_status"], "payment_status"),
        cancelledByWho:
            parseString(json?["cancelled_by_who"], "cancelled_by_who"),
        verificationCode:
            parseString(json?["verification_code"], "verification_code"),
        createdAt: parseDateTime(json?["created_at"], "created_at"),
        updatedAt: parseDateTime(json?["updated_at"], "updated_at"),
        user: json?["user"] == null ? null : User.fromJson(json?["user"]),
        driver:
            json?["driver"] == null ? null : Driver.fromJson(json?["driver"]),
        taxiOrder: json?["taxi_order"] == null
            ? null
            : TaxiOrder.fromJson(json?["taxi_order"]),
        statuses: json?["statuses"] is List
            ? (json?["statuses"] as List)
                .map((status) => OrderStatus.fromJson(status))
                .toList()
            : [],
      );
    } catch (e) {
      if (showParseText) {}
      return Order();
    }
  }

  Map<String, dynamic> toJson() => {
        "id": id,
        "user_id": userId,
        "driver_id": driverId,
        "payment_method_id": paymentMethodId,
        "payment_method":
            paymentMethodSlug == null ? null : {"slug": paymentMethodSlug},
        "tip": tip,
        "total": total,
        "discount": discount,
        "sub_total": subTotal,
        "markup_amount": markupAmount,
        "includes_ride_cover": includesRideCover,
        "includes_shower_cap": includesShowerCap,
        "can_rate": canRate,
        "can_rate_driver": canRateDriver,
        "type": type,
        "code": code,
        "coupon_code": couponCode,
        "note": note,
        if (hasLuggage != null) "has_luggage": hasLuggage,
        if (quantity != null) "quantity": quantity,
        "status": status,
        "reason": reason,
        "formatted_date": formattedDate,
        "payment_status": paymentStatus,
        "cancelled_by_who": cancelledByWho,
        "verification_code": verificationCode,
        "created_at": createdAt?.toIso8601String(),
        "updated_at": updatedAt?.toIso8601String(),
        "user": user?.toJson(),
        "driver": driver?.toJson(),
        "taxi_order": taxiOrder?.toJson(),
        "statuses": statuses.map((status) => status.toJson()).toList(),
      };

  bool get isCompleted =>
      ["delivered", "completed", "successful"].contains(status);

  bool get cancanRateDriver {
    return canRate == true &&
        driverId != null &&
        ["cancelled", "delivered"].contains(status);
  }

  bool get hasAssignedDriver => driver != null || (driverId ?? 0) > 0;

  bool hadDriverAt(OrderStatus event) {
    // Assignment may arrive after the latest pending event was recorded.
    if (status?.trim().toLowerCase() == 'pending' &&
        !statuses.any((other) => (other.id ?? 0) > (event.id ?? 0))) {
      return hasAssignedDriver;
    }
    return (event.orderDriverId ?? 0) > 0;
  }

  double? get partnerFee => taxiOrder?.partnerFee;

  bool get usesBackendPartnerFare {
    final bookingType = taxiOrder?.partnerBookingType;
    return bookingType == "guest" || bookingType == "staff" || partnerFee != null;
  }

  double get resolvedMarkupAmount {
    if (usesBackendPartnerFare) return taxiOrder?.partnerMarkupAmount ?? 0;
    return taxiOrder?.partnerMarkupAmount ?? markupAmount ?? 0;
  }

  double visibleProviderGuestMarkupAmount({
    double fallbackMarkupAmount = 0,
  }) {
    if (!appearsToBeProviderGuestFare &&
        !(needsLegacyFareMetadata && fallbackMarkupAmount > 0 &&
            (discount ?? 0) <= 0)) {
      return 0;
    }
    if (usesBackendPartnerFare || resolvedMarkupAmount > 0) {
      return resolvedMarkupAmount;
    }
    return fallbackMarkupAmount > 0 ? fallbackMarkupAmount : 0;
  }

  double visiblePayableFare({
    double fallbackMarkupAmount = 0,
  }) {
    if (usesBackendPartnerFare || taxiOrder?.partnerMarkupInTotal == true) {
      return total ?? 0;
    }
    return (total ?? 0) +
        visibleProviderGuestMarkupAmount(
          fallbackMarkupAmount: fallbackMarkupAmount,
        );
  }

  double visibleBaseFare({
    double fallbackMarkupAmount = 0,
  }) {
    if (hasLuggageFee) {
      final pickupFee =
          taxiOrder?.pickupFee ?? taxiOrder?.tripDetails?.pickupChargeFee ?? 0;
      return (visiblePayableFare(fallbackMarkupAmount: fallbackMarkupAmount) -
              pickupFee)
          .clamp(0.0, double.infinity);
    }
    if (appearsToBeProviderGuestFare) {
      return visiblePayableFare(
        fallbackMarkupAmount: fallbackMarkupAmount,
      );
    }
    final subTotalValue = subTotal ?? 0;
    if (subTotalValue > 0) {
      return subTotalValue;
    }
    return total ?? 0;
  }

  bool get hasLuggageFee =>
      (taxiOrder?.luggageFee ?? taxiOrder?.tripDetails?.luggageFee ?? 0) > 0;

  String? get recordedPartnerBookingType {
    final bookingType =
        taxiOrder?.partnerBookingType ?? taxiOrder?.legacyPartnerBookingType;
    if (bookingType == "guest" || bookingType == "staff") return bookingType;
    return null;
  }

  bool get hasLegacyPartnerAddOns =>
      !usesBackendPartnerFare &&
      taxiOrder?.isWalkIn != true &&
      includesRideCover == true &&
      includesShowerCap == true;

  bool get needsLegacyFareMetadata =>
      !usesBackendPartnerFare &&
      resolvedMarkupAmount <= 0 &&
      (recordedPartnerBookingType == "guest" ||
          (taxiOrder?.hasLegacyPartnerBookingSnapshot != true &&
              recordedPartnerBookingType == null && hasLegacyPartnerAddOns));

  bool get isProviderBooking =>
      usesBackendPartnerFare ||
      recordedPartnerBookingType != null ||
      (taxiOrder?.isWalkIn != true && resolvedMarkupAmount > 0) ||
      (taxiOrder?.hasLegacyPartnerBookingSnapshot != true &&
          hasLegacyPartnerAddOns && couponCode?.toUpperCase() == "STAFF");

  bool get appearsToBeProviderGuestFare =>
      recordedPartnerBookingType == "guest" ||
      (recordedPartnerBookingType == null &&
          isProviderBooking &&
          (discount ?? 0) <= 0);

  bool get appearsToBeProviderStaffFare =>
      recordedPartnerBookingType == "staff" ||
      (recordedPartnerBookingType == null &&
          isProviderBooking &&
          (discount ?? 0) > 0);

  String get paymentLabel => switch (paymentMethodSlug?.toLowerCase()) {
        "cash" => "Cash",
        "wallet" || "load" => "Load",
        _ => paymentMethodId == 1 ? "Cash" : "Load",
      };

  bool get isSpotBooking => !isProviderBooking && taxiOrder?.isWalkIn == true;

  bool get isNormalBooking => !isProviderBooking && taxiOrder?.isWalkIn != true;

  String get bookingSourceLabel {
    if (isSpotBooking) {
      return "Via Spot";
    }
    return "Via App";
  }

  gmaps.LatLng get driverLatLng => gmaps.LatLng(
        driver?.lat ?? 0.0,
        driver?.lng ?? 0.0,
      );
}

class OrderStatus {
  int? id;
  String? name;
  String? reason;
  String? modelType;
  int? modelId;
  int? orderDriverId;
  DateTime? createdAt;
  DateTime? updatedAt;

  OrderStatus({
    this.id,
    this.name,
    this.reason,
    this.modelType,
    this.modelId,
    this.orderDriverId,
    this.createdAt,
    this.updatedAt,
  });

  factory OrderStatus.fromJson(Map<String, dynamic>? json) {
    try {
      return OrderStatus(
        id: parseInt(json?["id"], "id"),
        name: parseString(json?["name"], "name"),
        reason: parseString(json?["reason"], "reason"),
        modelType: parseString(json?["model_type"], "model_type"),
        modelId: parseInt(json?["model_id"], "model_id"),
        orderDriverId: parseInt(json?["order_driver_id"], "order_driver_id"),
        createdAt: parseDateTime(json?["created_at"], "created_at"),
        updatedAt: parseDateTime(json?["updated_at"], "updated_at"),
      );
    } catch (_) {
      return OrderStatus();
    }
  }

  Map<String, dynamic> toJson() => {
        "id": id,
        "name": name,
        "reason": reason,
        "model_type": modelType,
        "model_id": modelId,
        "order_driver_id": orderDriverId,
        "created_at": createdAt?.toIso8601String(),
        "updated_at": updatedAt?.toIso8601String(),
      };
}
