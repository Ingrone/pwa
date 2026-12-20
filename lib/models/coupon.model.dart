import "dart:convert";

import "package:pwa/utils/functions.dart";

Coupon couponFromJson(String str) => Coupon.fromJson(json.decode(str));

String couponToJson(Coupon data) => json.encode(data.toJson());

typedef CouponTrip = ({
  double pickupLat,
  double pickupLng,
  double dropoffLat,
  double dropoffLng,
});

extension CouponCoordinates on CouponTrip {
  bool get isUsable {
    bool valid(double lat, double lng) =>
        lat.abs() <= 90 && lng.abs() <= 180 && (lat != 0 || lng != 0);
    return valid(pickupLat, pickupLng) &&
        valid(dropoffLat, dropoffLng) &&
        (pickupLat != dropoffLat || pickupLng != dropoffLng);
  }

  Map<String, double> get query => {
        'pickup_lat': pickupLat,
        'pickup_lng': pickupLng,
        'dropoff_lat': dropoffLat,
        'dropoff_lng': dropoffLng,
      };
}

class CouponArea {
  const CouponArea(this.id, this.name);
  final int? id;
  final String name;

  static List<CouponArea> fromList(dynamic raw) => [
        if (raw is List)
          for (final area in raw.whereType<Map>())
            CouponArea(
                parseInt(area['id'], 'id'), area['name']?.toString() ?? ''),
      ];

  Map<String, dynamic> toJson() => {'id': id, 'name': name};
}

class CouponCheckException implements Exception {
  const CouponCheckException(this.message,
      {this.status, this.errorCode, this.areas = const []});
  final String message;
  final int? status;
  final String? errorCode;
  final List<CouponArea> areas;

  @override
  String toString() => message;
}

bool? _flag(dynamic value) => switch (value) {
      true || 1 || '1' || 'true' => true,
      false || 0 || '0' || 'false' => false,
      _ => null,
    };

class Coupon {
  final int? id;
  final int? vendorTypeId;
  final String? code;
  final String? description;
  final double? discount;
  final double? minOrderAmount;
  final double? maxCouponAmount;
  final int? percentage;
  final DateTime? expiresOn;
  final dynamic times;
  final int? useLeft;
  final bool? expired;
  final bool? isActive;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final String? formattedExpiresOn;

  final int? timesPerDay;
  final List<int> couponAreaIds;
  final List<CouponArea> areas;
  final bool? allowRide;
  final bool? allowPautos;
  final bool? allowDelivery;
  final bool? areaRestricted;
  final bool? areaValid;
  final String? areaMatch;
  final String? areaMessage;
  const Coupon({
    this.timesPerDay,
    this.couponAreaIds = const [],
    this.areas = const [],
    this.allowRide,
    this.allowPautos,
    this.allowDelivery,
    this.areaRestricted,
    this.areaValid,
    this.areaMatch,
    this.areaMessage,
    this.id,
    this.vendorTypeId,
    this.code,
    this.description,
    this.discount,
    this.minOrderAmount,
    this.maxCouponAmount,
    this.percentage,
    this.expiresOn,
    this.times,
    this.useLeft,
    this.expired,
    this.isActive,
    this.createdAt,
    this.updatedAt,
    this.formattedExpiresOn,
  });

  factory Coupon.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const Coupon();

    return Coupon(
      areaMessage: json['area_message']?.toString(),
      areaMatch: json['area_match']?.toString(),
      areaValid: _flag(json['area_valid']),
      areaRestricted: _flag(json['area_restricted']),
      allowDelivery: _flag(json['allow_delivery']),
      allowPautos: _flag(json['allow_pautos']),
      allowRide: _flag(json['allow_ride']),
      areas: CouponArea.fromList(json['areas']),
      couponAreaIds: [
        if (json['coupon_area_ids'] is List)
          for (final id in json['coupon_area_ids'])
            if (int.tryParse('$id') case final int parsed) parsed
      ],
      timesPerDay: parseInt(json['times_per_day'], 'times_per_day'),
      id: parseInt(json["id"], "id"),
      vendorTypeId: parseInt(json["vendor_type_id"], "vendor_type_id"),
      code: parseString(json["code"], "code"),
      description: parseString(json["description"], "description"),
      discount: parseDouble(json["discount"], "discount"),
      minOrderAmount: parseDouble(json["min_order_amount"], "min_order_amount"),
      maxCouponAmount:
          parseDouble(json["max_coupon_amount"], "max_coupon_amount"),
      percentage: parseInt(json["percentage"], "percentage"),
      expiresOn: parseDateTime(json["expires_on"], "expires_on"),
      times: json["times"],
      expired: _flag(json["expired"]),
      useLeft: parseInt(json["use_left"], "use_left"),
      isActive: _flag(json["is_active"]),
      createdAt: parseDateTime(json["created_at"], "created_at"),
      updatedAt: parseDateTime(json["updated_at"], "updated_at"),
      formattedExpiresOn:
          parseString(json["formatted_expires_on"], "formatted_expires_on"),
    );
  }

  Map<String, dynamic> toJson() => {
        'times_per_day': timesPerDay,
        'coupon_area_ids': couponAreaIds,
        'areas': areas.map((area) => area.toJson()).toList(),
        'allow_ride': allowRide,
        'allow_pautos': allowPautos,
        'allow_delivery': allowDelivery,
        'area_restricted': areaRestricted,
        'area_valid': areaValid,
        'area_match': areaMatch,
        'area_message': areaMessage,
        "id": id,
        "vendor_type_id": vendorTypeId,
        "code": code,
        "description": description,
        "discount": discount,
        "min_order_amount": minOrderAmount,
        "max_coupon_amount": maxCouponAmount,
        "percentage": percentage,
        "expires_on": expiresOn?.toIso8601String(),
        "times": times,
        "expired": expired,
        "use_left": useLeft,
        "is_active": isActive,
        "created_at": createdAt?.toIso8601String(),
        "updated_at": updatedAt?.toIso8601String(),
        "formatted_expires_on": formattedExpiresOn,
      };

  bool get isExpired =>
      expired == true ||
      (expiresOn != null && DateTime.now().isAfter(expiresOn!));

  bool get isValid =>
      isActive == true && useLeft != null && useLeft! > 0 && !isExpired;

  bool get usesPercentageDiscount => (percentage ?? 0) > 0;

  double get discountValue => discount ?? 0;

  double validateDiscount(double amount, double discountAmount) {
    if (minOrderAmount != null && amount < minOrderAmount!) {
      throw "Order amount is less than coupon minimum allowed order";
    }

    if (maxCouponAmount != null && discountAmount > maxCouponAmount!) {
      return maxCouponAmount!;
    }

    return discountAmount;
  }
}
