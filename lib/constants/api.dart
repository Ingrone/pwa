class Api {
  static const String baseUrl = 'https://ppctoda.com/api';

  static const fcm = "/fcm";
  static const travailLaunch = "/explore/travail/launch";

  /// Config
  static const banners = "/banners";
  static const coupons = "/coupons";
  static const appConfigs = "/config/app";
  static const homeConfigs = "/config/home";

  /// Geo
  static const geoPolylines = "/geo/v2/polylines";
  static const geoAddresses = "/geo/v2/addresses";
  static const geoCoordinates = "/geo/v2/coordinates";

  /// Load
  static const loadBuy = "/load/buy";
  static const partnerBookingMarkup = "/partner/booking-markup";
  static const loadBalance = "/load/balance";
  static const loadTransfer = "/load/transfer";
  static const loadTransactions = "/wallet/transactions";

  /// static const loadTransactions = "/load/transactions";

  /// Auth
  static const authUser = "/auth/user";
  static const authSend = "/auth/send";
  static const authCheck = "/auth/check";
  static const authPhone = "/auth/phone";
  static const authVerify = "/auth/verify";
  // static const authSignUp = "/auth/signup";
  static const authSignUp = "/register";
  // static const authSignIn = "/auth/signin";
  static const authSignIn = "/login";
  static const authUpdate = "/auth/update";
  static const authDelete = "/auth/delete";
  static const googleLogin = "/social/login";
  static const authSignOut = "/auth/signout";
  static const authForgot = "/auth/password/forgot";
  static const authChange = "/auth/password/change";

  /// Booking
  static const bookingRating = /*"/booking/rating" ??*/ "/rating";
  static const bookingOrders = /*"/booking/orders" ??*/ "/orders";
  static const bookingReport = /*"/booking/report" ??*/ "/report";
  static const bookingLast = /*"/booking/last/order" ??*/ "/taxi/last/order";
  static const bookingChat = /*"/booking/chat/notify" ??*/ "/chat/notification";
  static const bookingSubmit = /*"/booking/order/submit" ??*/
      "/taxi/book/order";
  static const bookingCancel = /*"/booking/orders/cancel" ??*/
      "/taxi/order/cancel";
  static const bookingCurrent = /*"/booking/current/order" ??*/
      "/taxi/current/order";
  static const bookingLocation = /*"/booking/location/sync" ??*/
      "/sync_location";
  static const bookingVehicles = /*"/booking/vehicle/types" ??*/
      "/vehicle/types";
  static const bookingDriverInfo = /*"/booking/driver/info" ??*/
      "/taxi/driver/info";
  static const bookingDriver = /*"/booking/current/order/driver" ??*/
      "/taxi/current/order_driver";
  static const bookingPricing = /*"/booking/vehicle/types/pricing" ??*/
      "/vehicle/types/pricing";
  static const bookingAvailability = /*"/booking/location/availability" ??*/
      "/taxi/location/available";

  static String get terms {
    final webUrl = baseUrl.replaceAll('/api', '');
    return "$webUrl/admin123456/pages/terms";
  }

  static String get contactUs {
    final webUrl = baseUrl.replaceAll('/api', '');
    return "$webUrl/admin123456/pages/contact";
  }

  static String get privacyPolicy {
    final webUrl = baseUrl.replaceAll('/api', '');
    return "$webUrl/admin123456/privacy/policy";
  }
}
