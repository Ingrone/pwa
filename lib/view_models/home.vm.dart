import 'package:pwa/services/booking_chat_hint.dart';
import 'package:pwa/services/connection_banner.service.dart';
import 'package:pwa/services/booking_verification.dart';
// ignore_for_file: depend_on_referenced_packages

import 'package:pwa/services/booking_diagnostics.dart';
import 'dart:async';
import 'package:pwa/requests/load.request.dart';
import 'dart:convert';
import 'package:dash_chat_2/dash_chat_2.dart';
import 'package:get/get.dart';
import 'package:pwa/utils/data.dart';
import 'package:pwa/utils/load_text.dart';
import 'package:flutter/material.dart';
import 'package:pwa/utils/functions.dart';
import 'package:pwa/views/chat.view.dart';
import 'package:pwa/constants/lotties.dart';
import 'package:pwa/constants/strings.dart';
import 'package:pwa/utils/map_types.dart' as gmaps;
import 'package:pwa/models/order.model.dart';
import 'package:pwa/view_models/gmap.vm.dart';
import 'package:pwa/view_models/load.vm.dart';
import 'package:pwa/models/address.model.dart';
import 'package:pwa/requests/auth.request.dart';
import 'package:pwa/services/chat.service.dart';
import 'package:pwa/services/errands_chat.service.dart';
import 'package:pwa/services/auth.service.dart';
import 'package:pwa/models/chat.model.dart';
import 'package:pwa/models/coupon.model.dart';
import 'package:pwa/widgets/button.widget.dart';
import 'package:pwa/models/peer_user.model.dart';
import 'package:pwa/services/alert.service.dart';
import 'package:pwa/models/chat_entity.model.dart';
import 'package:pwa/models/coordinates.model.dart';
import 'package:pwa/services/storage.service.dart';
import 'package:pwa/models/vehicle_type.model.dart';
import 'package:pwa/models/service_option.dart';
import 'package:pwa/models/api_response.model.dart';
import 'package:pwa/requests/settings.request.dart';

class HomeViewModel extends GMapViewModel {
  // Do not interrupt startup, an active booking or a submission. Check
  // again after the read because a new assignment can arrive in flight.
  static Future<bool> safeToRestart() async {
    final vm = _activeHome;
    final actor = AuthService.currentUser?.id;
    final token = AuthService.bearerToken;
    if (vm == null || actor == null || token == null || token.isEmpty) {
      return false;
    }
    bool idle() => identical(vm, _activeHome) &&
        actor == AuthService.currentUser?.id && token == AuthService.bearerToken &&
        vm._homeReady && !vm.disposed && !vm.bookingActionsPaused &&
        vm.ongoingOrder == null && !vm.isResolvingInitialOngoingOrder && vm._submittingBookingFare == null &&
        dropoffAddress == null && vm._submittedBookingFare == null;
    if (!idle()) return false;
    try {
      final order = await vm.taxiRequest.ongoingOrderRequest()
          .timeout(const Duration(seconds: 5));
      return order == null && idle();
    } catch (_) {
      return false;
    }
  }


  final _chatRecovery = ChatRecovery();

  bool get _canRecoverChat =>
      _homeReady && !disposed && identical(this, _activeHome) &&
      !bookingUnverified && ongoingOrder == null &&
      !_isShowingTerminalOrderDialog && !_isHandlingCancelledOrderTransition &&
      !isResolvingInitialOngoingOrder && _submittingBookingFare == null && _submittedBookingFare == null;

  static Future<void> recoverBookingChat(Map data) async {
    final vm = _activeHome;
    final actor = AuthService.currentUser?.id;
    final token = AuthService.bearerToken;
    if (vm == null || actor == null || token == null || token.isEmpty ||
        !vm._canRecoverChat) { return; }
    final hint = BookingChatHint.parse(data);
    if (hint == null) return;
    await vm._chatRecovery.run(() async {
      // Give an existing assignment listener or resume read the first chance.
      await Future<void>.delayed(const Duration(milliseconds: 350));
      if (!vm._canRecoverChat || actor != AuthService.currentUser?.id ||
          token != AuthService.bearerToken || vm._chatReadBusy ||
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) { return; }
      bookingProbe((p) => p.emit(TracePoint.signalRefresh, id: hint.id, flag: true));
      await vm.getOngoingOrder(chatHint: hint);
    });
  }

  bool get _chatReadBusy => _currentReads > 0 || _isRefreshingOngoingOrderFromSignal;

  final _verification = BookingVerification();
  static HomeViewModel? _activeHome;
  bool _homeReady = false;
  bool get bookingUnverified => _verification.pending;

  int _currentReads = 0;

  Future<void> refreshAfterBackground() async {
    if (!_homeReady || disposed || _currentReads > 0 ||
        !identical(_activeHome, this) || AuthService.currentUser?.id == null ||
        isResolvingInitialOngoingOrder || _submittingBookingFare != null ||
        _isHandlingCancelledOrderTransition || _isShowingTerminalOrderDialog) {
      return;
    }
    if (bookingUnverified) {
      retryBookingVerification(manual: false);
      return;
    }
    final rank = _statusProgressRank(ongoingOrder?.status);
    if (rank > 0 && rank < 5) await getOngoingOrder();
  }

  void retryBookingVerification({bool manual = true}) {
    if (!_homeReady || disposed || _currentReads > 0 || !bookingUnverified) return;
    unawaited(_verification.retryNow(manual: manual));
  }

  void _onConnectionChange() {
    if (!_homeReady || disposed) return;
    if (ConnectionBannerService.connectionLost.value) {
      if (ongoingOrder != null) requireBookingVerification();
    } else {
      retryBookingVerification(manual: false);
    }
  }

  void requireBookingVerification() {
    if (disposed) return;
    final actor = AuthService.currentUser?.id;
    final changed = !bookingUnverified;
    _verification.require(
      active: () => _homeReady && !disposed && actor != null &&
          actor == AuthService.currentUser?.id,
      refresh: () async {
        if (_currentReads > 0 || isResolvingInitialOngoingOrder || _submittingBookingFare != null) return;
        final manual = _verification.manualRetry;
        int? attempt;
        bookingProbe((p) => attempt = p.retryStarted(manual: manual));
        try {
          await getOngoingOrder();
        } finally {
          if (!disposed && actor == AuthService.currentUser?.id) {
            bookingProbe((p) => p.retryFinished(attempt, !bookingUnverified));
          }
        }
      },
    );
    if (changed) notifyListeners();
  }

  bool get bookingActionsPaused => isResolvingInitialOngoingOrder || bookingUnverified || disposed;

  final ErrandsChatService _errandsChat;

  HomeViewModel({ErrandsChatService? errandsChat})
      : _errandsChat = errandsChat ?? ErrandsChatService() {
    loadBalanceNotifier.addListener(_onBalanceChanged);
    errandsNoteController.addListener(_clearErrandsNoteError);
  }

  void _onBalanceChanged() {
    if (!disposed) syncAutomaticPaymentMethodForCurrentBooking();
  }

  final ValueNotifier<double?> driverDistantFareNotifier = ValueNotifier(0.0);
  bool? userSeen;
  Timer? dbTimer;
  int paymentId = 1;
  int providerRiderTypeId = 1;
  Coupon? appliedCoupon;
  Coupon? providerStaffCoupon;
  String? dvrMessage;
  String? lastStatus;
  String cancelRequestStatus = "";
  Order? ongoingOrder;
  @override
  Order? get diagnosticOrder => ongoingOrder;

  Order? deliveredReceiptOrder;
  double rating = 5.0;
  int vehicleIndex = 0;
  bool snackShown = true;
  bool isDisabled = false;
  bool isPreparing = false;
  bool blockCamera = false;
  bool showAnalytics = false;
  bool isUpdatingRequestCancellation = false;
  bool isSendingQuickChat = false;
  Map<String, dynamic>? order;
  VehicleType? selectedVehicle;
  Map<String, dynamic>? cHeaders;
  double driverPositionRotation = 0;
  List<VehicleType> vehicleTypes = [];
  StreamSubscription? userUpdateStream;
  StreamSubscription? orderUpdateStream;
  AuthRequest authRequest = AuthRequest();
  SettingsRequest settingsRequest = SettingsRequest();
  Future<void>? _initialOngoingOrderFuture;
  bool isResolvingInitialOngoingOrder = false;
  bool _isDraggingOngoingMap = false;
  bool _isSyncingDriverLocation = false;
  bool _isRefreshingOngoingOrderFromSignal = false;
  bool _hasPendingSignalRefresh = false;
  String? _pendingSignalRefreshReason;
  bool _pendingSignalRefreshForceStop = false;
  Timer? _delayedSignalRefreshTimer;
  bool _isShowingTerminalOrderDialog = false;
  bool _isHandlingCancelledOrderTransition = false;
  bool _isPollingOngoingOrderWithoutDriver = false;
  bool hasHydratedOngoingOrderMeta = false;
  (int?, CouponTrip?)? _manualPaymentFor;
  double? _pendingStatusFareVisualOverride;
  double? _pendingBookingFareOverride;
  double _acceptedErrandsPickupFee = 0;
  double? _submittingBookingFare;
  ({int orderId, String note})? _submittedErrandsNote;

  String? get activeErrandsNote {
    final order = ongoingOrder;
    if (order == null ||
        !const {'pending', 'preparing', 'ready', 'enroute'}
            .contains(_normalizeOrderStatus(order.status))) {
      return null;
    }
    final submitted = _submittedErrandsNote;
    final fallback = submitted?.orderId == order.id ? submitted?.note : null;
    if (fallback == null && ServiceOption.fromOrder(order) != ServiceOption.errands) {
      return null;
    }
    final note = order.note?.trim();
    return note != null && note.isNotEmpty ? note : fallback;
  }

  bool get submittingErrands => isErrandsBooking && _submittingBookingFare != null;
  ({int orderId, double amount})? _submittedBookingFare;
  double? _pendingOngoingOrderFareOverride;
  String? _activeOrderStreamCode;
  int _orderStreamVersion = 0;
  String? _lastProcessedOrderSnapshotKey;
  String? _lastProcessedOrderSyncedAtKey;
  String? _latestFirestoreStatus;
  String? _latestFirestoreCancelRequestStatus;
  bool? _latestFirestoreUserSeen;
  String? _latestFirestoreDriverMessage;
  Object? _driverMessageRevision;
  String? _latchedUnreadHomePreviewKey;
  String? _acknowledgedHomePreviewKey;
  DateTime? _lastDriverSyncOrderRefreshAt;
  String? _driverLocationSyncOrderCode;
  String? _lastShownTerminalOrderDialogKey;
  gmaps.LatLng? _latestSyncedDriverLatLng;
  final TextEditingController promoCodeTEC = TextEditingController();
  final TextEditingController errandsNoteController = TextEditingController();
  static const int errandsNoteMinLength = 5;
  static const int errandsNoteMaxLength = 191;
  static const int errandsNoteMaxLines = 3;
  ServiceOption _bookingService = ServiceOption.express;
  ServiceOption get bookingService => _bookingService;
  bool _invalidErrandsNote = false;

  bool get invalidErrandsNote => _invalidErrandsNote;

  bool get _hasValidErrandsNote {
    final note = errandsNoteController.text.trim();
    return note.characters.length >= errandsNoteMinLength &&
        note.runes.length <= errandsNoteMaxLength &&
        isErrandsNoteWithinLineLimit(note);
  }

  void _clearErrandsNoteError() {
    if (!_invalidErrandsNote || !_hasValidErrandsNote) return;
    _invalidErrandsNote = false;
    notifyListeners();
  }

  bool get isErrandsBooking => bookingService == ServiceOption.errands;

  static bool isErrandsNoteWithinLineLimit(String note) =>
      RegExp(r'\r\n|\r|\n').allMatches(note).length < errandsNoteMaxLines;

  double? get _configuredLuggageFee {
    final value = double.tryParse(
      '${AppStrings.homeSettingsObject?["hasLuggageFee"] ?? ''}',
    );
    return value != null && value.isFinite && value >= 0 ? value : null;
  }

  double get _errandsLuggageFee => _configuredLuggageFee ?? 30;

  bool get usesEstimatedErrandsFee =>
      isErrandsBooking && _configuredLuggageFee == null;

  void selectErrandsBooking(bool selected, {bool deferPricing = false}) {
    selectBookingService(
      selected ? ServiceOption.errands : ServiceOption.express,
      deferPricing: deferPricing,
    );
  }

  void updateServiceForDropoff(Address? dropoff) {
    selectBookingService(bookingService.forDropoff(dropoff), deferPricing: true);
  }

  void selectHistoryService(ServiceOption service, {String? rebookNote}) {
    selectBookingService(service, deferPricing: true);
    if (service != ServiceOption.errands) return;
    _invalidErrandsNote = false;
    errandsNoteController.text = rebookNote?.trim() ?? '';
  }

  void selectBookingService(ServiceOption service, {bool deferPricing = false}) {
    if (!service.canBook || bookingService == service) return;
    final wasErrands = isErrandsBooking;
    _bookingService = service;
    if (wasErrands == isErrandsBooking) return;
    _pendingBookingFareOverride = null;
    _pendingStatusFareVisualOverride = null;
    if (!isErrandsBooking) {
      _invalidErrandsNote = false;
      errandsNoteController.clear();
    }
    if (!deferPricing) calculateTotalAmount();
  }

  bool _validateErrandsNote() {
    if (!isErrandsBooking || _hasValidErrandsNote) return true;
    if (errandsNoteController.text.trim().isEmpty) {
      errandsNoteController.clear();
    }
    _invalidErrandsNote = true;
    notifyListeners();
    showError('Please enter a valid instruction.');
    return false;
  }

  String get currentBookingTypeLabel {
    if (!isBool(AuthService.currentUser?.isProvider)) {
      return "normal";
    }
    return providerRiderTypeId == 8 ? "staff" : "guest";
  }

  String orderBookingTypeLabel(Order? order) {
    if (order == null) {
      return "unknown";
    }
    if (order.appearsToBeProviderStaffFare) {
      return "staff";
    }
    if (order.appearsToBeProviderGuestFare) {
      return "guest";
    }
    if (order.isNormalBooking) {
      return "normal";
    }
    return "unknown";
  }

  bool isEnrouteOrBeyondStatus(String? status) {
    final normalized = (status ?? "").trim().toLowerCase();
    return [
      "enroute",
      "delivered",
      "completed",
      "successful",
      "cancelled",
    ].contains(normalized);
  }

  bool isCompletedReceiptStatus(String? status) {
    final normalized = (status ?? "").trim().toLowerCase();
    return [
      "delivered",
      "completed",
      "successful",
    ].contains(normalized);
  }

  Order? get completedReceiptOrder {
    if (_isValidCompletedReceiptOrder(ongoingOrder)) {
      return ongoingOrder;
    }
    if (_isValidCompletedReceiptOrder(deliveredReceiptOrder)) {
      return deliveredReceiptOrder;
    }
    return null;
  }

  bool get hasCompletedReceiptOrder => completedReceiptOrder != null;

  bool get shouldShowCompletedReceiptOverlay {
    final receiptOrder = completedReceiptOrder;
    return receiptOrder != null &&
        _isValidCompletedReceiptOrder(receiptOrder) &&
        receiptOrder.id == bookingId;
  }

  double resolvedVisibleOrderFareForDisplay(Order? order) {
    if (order == null) return 0;
    final code = order.code;
    final legacyMarkup = code != null && code == _activeOrderStreamCode &&
            order.needsLegacyFareMetadata
        ? parseDouble(this.order?["markup_amount"], "markup_amount") ?? 0.0
        : 0.0;
    return order.visiblePayableFare(fallbackMarkupAmount: legacyMarkup);
  }

  double get displayedCompletedReceiptFare {
    final receiptOrder = completedReceiptOrder;
    return resolvedVisibleOrderFareForDisplay(receiptOrder);
  }

  bool get hasAcceptedCancelRequest =>
      cancelRequestStatus.trim().toLowerCase() == "accepted";

  bool get hasDriverChatMessage {
    final message = (dvrMessage ?? "").trim().toLowerCase();
    return message.isNotEmpty && message != "null";
  }

  bool _isCancelRequestResolutionStatus(String? status) {
    final normalized = (status ?? "").trim().toLowerCase();
    return normalized == "accepted" || normalized == "rejected";
  }

  bool _isCancelRequestResolutionMessage(String? message) {
    final normalized = (message ?? "").trim().toLowerCase();
    return normalized.contains("cancel request") &&
        (normalized.contains("has accepted") ||
            normalized.contains("has rejected"));
  }

  bool get isShowingTerminalOrderTransition =>
      _isHandlingCancelledOrderTransition || _isShowingTerminalOrderDialog;

  String? _homePreviewKey(String? message) {
    final orderCode = (ongoingOrder?.code ?? "").trim();
    final normalizedMessage = (message ?? "").trim();
    if (orderCode.isEmpty ||
        normalizedMessage.isEmpty ||
        normalizedMessage.toLowerCase() == "null") {
      return null;
    }
    return "$orderCode|${_driverMessageRevision ?? ""}|$normalizedMessage";
  }

  void _acknowledgeHomeChatPreviewLocally() {
    final previewKey = _homePreviewKey(dvrMessage);
    if (previewKey != null) {
      _acknowledgedHomePreviewKey = previewKey;
      if (_latchedUnreadHomePreviewKey == previewKey) {
        _latchedUnreadHomePreviewKey = null;
      }
    }
    userSeen = true;
    _latestFirestoreUserSeen = true;
  }

  bool get shouldShowHomeChatPreview {
    final message = (dvrMessage ?? "").trim();
    final status = _normalizeOrderStatus(ongoingOrder?.status);
    return ongoingOrder != null &&
        status != "cancelled" &&
        message.isNotEmpty &&
        message.toLowerCase() != "null" &&
        !isBool(userSeen);
  }

  Future<void> markCurrentOrderUserSeen({
    bool syncRemote = true,
  }) async {
    if (ongoingOrder == null) {
      return;
    }
    final orderCode = ongoingOrder?.code?.trim();
    _acknowledgeHomeChatPreviewLocally();
    notifyListeners();
    if (syncRemote && orderCode != null && orderCode.isNotEmpty) {
      try {
        await fbStore.collection("orders").doc(orderCode).update(
          {
            "userSeen": true,
          },
        );
      } catch (_) {}
    }
  }

  String _normalizeOrderStatus(String? status) {
    final normalized = (status ?? "").trim().toLowerCase();
    switch (normalized) {
      case "ongoing":
        return "enroute";
      default:
        return normalized;
    }
  }

  bool _isMeaningfulOrderStatus(String? status) {
    final normalized = _normalizeOrderStatus(status);
    return normalized.isNotEmpty && normalized != "null";
  }

  bool _shouldAttemptCompletedReceiptRestoreFromFetchedNull(
    String previousOrderStatus,
  ) {
    final normalized = _normalizeOrderStatus(previousOrderStatus);
    if (bookingId == 0 || normalized.isEmpty || normalized == "null") {
      return false;
    }
    if (normalized == "cancelled" || normalized == "failed") {
      return false;
    }
    return true;
  }

  int _statusProgressRank(String? status) {
    switch (_normalizeOrderStatus(status)) {
      case "pending":
        return 1;
      case "preparing":
        return 2;
      case "ready":
        return 3;
      case "enroute":
        return 4;
      case "delivered":
      case "completed":
      case "successful":
        return 5;
      case "failed":
      case "cancelled":
        return 6;
      default:
        return 0;
    }
  }

  bool _shouldIgnoreFirestoreStatusRegression({
    required String currentStatus,
    required String nextStatus,
    bool allowRegression = false,
  }) {
    if (allowRegression) {
      return false;
    }
    if (!_isMeaningfulOrderStatus(currentStatus) ||
        !_isMeaningfulOrderStatus(nextStatus)) {
      return false;
    }
    if (nextStatus == "cancelled" || nextStatus == "failed") {
      return false;
    }
    return _statusProgressRank(nextStatus) < _statusProgressRank(currentStatus);
  }

  bool _shouldKeepFresherFirestoreStatusOverFetchedBackend({
    required String fetchedBackendStatus,
    required bool refresh,
    String? signalReason,
  }) {
    if (refresh || !_isMeaningfulOrderStatus(fetchedBackendStatus)) {
      return false;
    }
    final normalizedSignalReason = (signalReason ?? "").trim();
    final isFirestoreFollowUpRefresh = normalizedSignalReason ==
            "pending_status_changed" ||
        normalizedSignalReason == "pending_status_changed_delayed" ||
        normalizedSignalReason == "status_change_without_driver_change" ||
        normalizedSignalReason == "status_change_without_driver_change_delayed";
    if (!isFirestoreFollowUpRefresh) {
      return false;
    }
    if (fetchedBackendStatus == "cancelled" ||
        fetchedBackendStatus == "failed") {
      return false;
    }

    final latestSignalStatus = _normalizeOrderStatus(_latestFirestoreStatus);
    if (!_isMeaningfulOrderStatus(latestSignalStatus)) {
      return false;
    }
    if (latestSignalStatus == "cancelled" ||
        latestSignalStatus == "failed" ||
        isCompletedReceiptStatus(latestSignalStatus)) {
      return false;
    }

    return _statusProgressRank(latestSignalStatus) >
        _statusProgressRank(fetchedBackendStatus);
  }

  bool _isValidCompletedReceiptOrder(Order? order) {
    if (order == null || !isCompletedReceiptStatus(order.status)) {
      return false;
    }
    final pickupAddress = (order.taxiOrder?.pickupAddress ?? "").trim();
    final dropoffAddress = (order.taxiOrder?.dropoffAddress ?? "").trim();
    return order.id != null &&
        pickupAddress.isNotEmpty &&
        pickupAddress.toLowerCase() != "null" &&
        dropoffAddress.isNotEmpty &&
        dropoffAddress.toLowerCase() != "null" &&
        order.total != null &&
        order.paymentMethodId != null;
  }

  Map<String, Object?> debugCompletedReceiptOrderState(Order? order) {
    final pickupAddress = (order?.taxiOrder?.pickupAddress ?? "").trim();
    final dropoffAddress = (order?.taxiOrder?.dropoffAddress ?? "").trim();
    return {
      "id": order?.id,
      "status": order?.status,
      "normalizedStatus": _normalizeOrderStatus(order?.status),
      "isCompletedReceiptStatus": isCompletedReceiptStatus(order?.status),
      "pickupAddress": pickupAddress,
      "dropoffAddress": dropoffAddress,
      "hasPickupAddress":
          pickupAddress.isNotEmpty && pickupAddress.toLowerCase() != "null",
      "hasDropoffAddress":
          dropoffAddress.isNotEmpty && dropoffAddress.toLowerCase() != "null",
      "total": order?.total,
      "paymentMethodId": order?.paymentMethodId,
      "isValidCompletedReceiptOrder": _isValidCompletedReceiptOrder(order),
    };
  }

  void _cacheDeliveredReceiptOrderIfValid(Order? order) {
    if (_isValidCompletedReceiptOrder(order)) {
      deliveredReceiptOrder = order;
    }
  }

  void _resetTerminalDialogKeyForActiveNonTerminalOrder() {
    final activeOrderId = ongoingOrder?.id ?? bookingId;
    if (activeOrderId == 0) {
      return;
    }
    final status = _normalizeOrderStatus(ongoingOrder?.status);
    final isTerminalStatus = status == "cancelled" ||
        status == "failed" ||
        isCompletedReceiptStatus(status);
    if (isTerminalStatus) {
      return;
    }
    final expectedPrefix = "$activeOrderId|";
    if ((_lastShownTerminalOrderDialogKey ?? "").startsWith(expectedPrefix)) {
      _lastShownTerminalOrderDialogKey = null;
    }
  }

  Future<void> _refreshOngoingOrderFromSignal({
    required String reason,
    bool forceStop = false,
  }) async {
    if (_isRefreshingOngoingOrderFromSignal) {
      bookingProbe(
        (p) => p.emit(TracePoint.refreshQueued, order: ongoingOrder),
      );
      _hasPendingSignalRefresh = true;
      _pendingSignalRefreshReason = reason;
      _pendingSignalRefreshForceStop =
          _pendingSignalRefreshForceStop || forceStop;
      return;
    }
    bookingProbe((p) => p.emit(TracePoint.signalRefresh, order: ongoingOrder));
    _isRefreshingOngoingOrderFromSignal = true;
    try {
      await getOngoingOrder(
        forceStop: forceStop,
        signalReason: reason,
      );
    } finally {
      _isRefreshingOngoingOrderFromSignal = false;
      final shouldReplayPendingRefresh = _hasPendingSignalRefresh;
      final replayReason =
          _pendingSignalRefreshReason ?? "pending_signal_refresh";
      final replayForceStop = _pendingSignalRefreshForceStop;
      _hasPendingSignalRefresh = false;
      _pendingSignalRefreshReason = null;
      _pendingSignalRefreshForceStop = false;
      if (shouldReplayPendingRefresh) {
        await _refreshOngoingOrderFromSignal(
          reason: replayReason,
          forceStop: replayForceStop,
        );
      }
    }
  }

  void _scheduleDelayedSignalRefresh({
    required String reason,
    bool forceStop = false,
    Duration delay = const Duration(milliseconds: 1200),
  }) {
    final orderCode = (ongoingOrder?.code ?? "").trim();
    if (orderCode.isEmpty) {
      tempTimerDebug(
        "home.delayed_signal_refresh",
        "skip_missing_order_code",
        details: {
          "reason": reason,
          "forceStop": forceStop,
        },
      );
      return;
    }
    final instanceId = nextTempTimerInstanceId("home.delayed_signal_refresh");
    tempTimerDebug(
      "home.delayed_signal_refresh",
      "schedule",
      details: {
        "instanceId": instanceId,
        "reason": reason,
        "forceStop": forceStop,
        "delayMs": delay.inMilliseconds,
        "orderCode": orderCode,
      },
    );
    _cancelDelayedSignalRefreshTimer();
    _delayedSignalRefreshTimer = Timer(delay, () async {
      _delayedSignalRefreshTimer = null;
      final currentOrderCode = (ongoingOrder?.code ?? "").trim();
      if (currentOrderCode.isEmpty || currentOrderCode != orderCode) {
        tempTimerDebug(
          "home.delayed_signal_refresh",
          "fire_ignored_order_changed",
          details: {
            "instanceId": instanceId,
            "reason": reason,
            "scheduledOrderCode": orderCode,
            "currentOrderCode": currentOrderCode,
          },
        );
        return;
      }
      tempTimerDebug(
        "home.delayed_signal_refresh",
        "fire",
        details: {
          "instanceId": instanceId,
          "reason": reason,
          "forceStop": forceStop,
          "orderCode": orderCode,
        },
      );
      await _refreshOngoingOrderFromSignal(
        reason: "${reason}_delayed",
        forceStop: forceStop,
      );
    });
    if (_delayedSignalRefreshTimer != null) {
      attachTempTimerInstanceId(_delayedSignalRefreshTimer!, instanceId);
    }
  }

  void _cancelDelayedSignalRefreshTimer() {
    if (_delayedSignalRefreshTimer != null) {
      tempTimerDebug(
        "home.delayed_signal_refresh",
        "cancel",
        details: {
          "instanceId": tempTimerInstanceId(_delayedSignalRefreshTimer),
        },
      );
    }
    _delayedSignalRefreshTimer?.cancel();
    _delayedSignalRefreshTimer = null;
  }

  Future<Order?> _fetchCompletedReceipt(int orderId) async {
    try {
      final lastOrder = await taxiRequest.lastOrderRequest();
      if (lastOrder?.id == orderId &&
          _isValidCompletedReceiptOrder(lastOrder)) {
        return lastOrder;
      }
    } catch (_) {}
    return null;
  }

  Future<bool> _restoreCompletedReceiptOrderForCurrentBooking({
    bool requireFresh = false,
  }) async {
    final orderId = bookingId;
    if (orderId == 0) return false;

    final previous = ongoingOrder;
    final version = _refreshVersion;
    final actor = AuthService.currentUser?.id;
    final receipt = await _fetchCompletedReceipt(orderId);
    if (disposed ||
        version != _refreshVersion ||
        actor != AuthService.currentUser?.id ||
        !identical(previous, ongoingOrder) ||
        bookingId != orderId) {
      return false;
    }

    if (receipt != null) {
      ongoingOrder = receipt;
      deliveredReceiptOrder = receipt;
      lastStatus = receipt.status;
      return true;
    }
    if (requireFresh) return false;

    _cacheDeliveredReceiptOrderIfValid(ongoingOrder);
    if (!_isValidCompletedReceiptOrder(deliveredReceiptOrder) ||
        deliveredReceiptOrder?.id != orderId) {
      return false;
    }
    ongoingOrder = deliveredReceiptOrder;
    lastStatus = ongoingOrder?.status;
    return true;
  }

  bool _isCancelledStatusMismatch({
    required String currentStatus,
    required String firestoreStatus,
  }) {
    return false;
  }

  bool _shouldTriggerOngoingOrderRefreshFromDriverSync({
    required String orderCode,
  }) {
    final hasActiveOrderStream =
        orderUpdateStream != null && _activeOrderStreamCode == orderCode;
    if (!hasActiveOrderStream) {
      return true;
    }
    final lastRefreshAt = _lastDriverSyncOrderRefreshAt;
    if (lastRefreshAt == null) {
      return true;
    }
    return DateTime.now().difference(lastRefreshAt) >=
        const Duration(seconds: 30);
  }

  bool get canCancelAfterWaitWithoutDriverChat =>
      !hasDriverChatMessage &&
      _remainingCancelSecondsForOrder(ongoingOrder) == 0 &&
      !isEnrouteOrBeyondStatus(ongoingOrder?.status);

  bool get canRebookAfterWaitWithoutDriverChat =>
      !hasDriverChatMessage &&
      _remainingRebookSecondsForOrder(ongoingOrder) == 0 &&
      !isEnrouteOrBeyondStatus(ongoingOrder?.status);

  bool get canCancelWithAcceptedRequest {
    if (!hasAcceptedCancelRequest) {
      return false;
    }
    final normalizedStatus = _normalizeOrderStatus(ongoingOrder?.status);
    return normalizedStatus != "cancelled" &&
        normalizedStatus != "failed" &&
        !isCompletedReceiptStatus(normalizedStatus);
  }

  int? get _driverSearchVehicleTypeId =>
      selectedVehicle?.id ??
      ongoingOrder?.driver?.vehicle?.vehicleType?.id ??
      ongoingOrder?.taxiOrder?.vehicleTypeId;

  double get _driverSearchPickupKmLimit =>
      selectedVehicle?.pickupKmLimit ??
      ongoingOrder?.driver?.vehicle?.vehicleType?.pickupKmLimit ??
      ongoingOrder?.taxiOrder?.vehicleType?.pickupKmLimit ??
      0.0;

  double get _driverDistantPayableFare {
    if (ongoingOrder != null) {
      return resolvedVisibleOrderFareForDisplay(ongoingOrder);
    }
    return totalAmountNotifier.value ?? total ?? selectedVehicle?.total ?? 0.0;
  }

  double get _driverDistantDialogBaseFare {
    final order = ongoingOrder;
    if (order != null && order.hasLuggageFee) {
      return order.visibleBaseFare();
    }
    final ongoingSubTotal = ongoingOrder?.subTotal ?? 0;
    if (ongoingSubTotal > 0) {
      return ongoingSubTotal;
    }
    return _driverDistantPayableFare;
  }

  double _resolvedDriverDistantDialogBaseFare() {
    if (ongoingOrder != null) {
      return _driverDistantDialogBaseFare;
    }
    if (isBool(AuthService.currentUser?.isProvider) &&
        providerRiderTypeId == 8 &&
        availableDriver != null) {
      final pickupDropoffSubtotal =
          availableDriver?.pickupDropoffSubtotal ?? selectedVehicle?.total ?? 0;
      final baseFare = pickupDropoffSubtotal +
          _partnerFee -
          _resolvedProviderStaffWholePesoDiscount(
            rawSubTotal: (selectedVehicle?.total ?? 0) + _partnerFee,
          );
      if (baseFare > 0) {
        return baseFare;
      }
    }
    return _driverDistantDialogBaseFare;
  }

  double get currentOngoingOrderPayableFare {
    return resolvedVisibleOrderFareForDisplay(ongoingOrder);
  }

  double get displayedPreBookingFare {
    if (_submittingBookingFare case final fare?) return fare;
    if (isErrandsBooking && selectedVehicle != null) {
      final pickupFee = _pendingBookingFareOverride == null
          ? 0.0
          : _acceptedErrandsPickupFee;
      return _errandsFare(pickupFee: pickupFee);
    }
    final quotedFare = _pendingBookingFareOverride;
    if (quotedFare != null) return quotedFare;
    if (selectedVehicle == null) {
      return _resolvedBookingPayableFare;
    }
    if (isBool(AuthService.currentUser?.isProvider) &&
        providerRiderTypeId == 8) {
      final subTotalWithPartnerFee =
          (selectedVehicle?.total ?? 0) + _partnerFee;
      final displayFare = _normalizeWholePeso(
        subTotalWithPartnerFee -
            _resolvedProviderStaffWholePesoDiscount(
              rawSubTotal: subTotalWithPartnerFee,
            ),
      );
      if (displayFare > 0) {
        return displayFare;
      }
    }
    return _resolvedBookingPayableFare;
  }

  double _errandsFare({double pickupFee = 0}) {
    final vehicle = selectedVehicle;
    if (vehicle == null) return 0;
    // The server applies coupons to the subtotal including the luggage fee.
    final isPartner = isBool(AuthService.currentUser?.isProvider);
    final subtotal = (vehicle.total ?? 0) +
        pickupFee +
        (isPartner ? _partnerFee : 0) +
        _errandsLuggageFee;
    if (isPartner) {
      if (providerRiderTypeId == 8) {
        return _normalizeWholePeso(
          subtotal -
              _resolvedProviderStaffWholePesoDiscount(rawSubTotal: subtotal),
        ).clamp(0.0, double.infinity);
      }
      return _normalizeWholePeso(subtotal + providerMarkupAmount);
    }
    final coupon = appliedCoupon;
    if (coupon == null) return subtotal;
    try {
      if (coupon.usesPercentageDiscount) {
        return (subtotal - _resolveCouponDiscountAmount(coupon, subtotal))
            .roundToDouble()
            .clamp(0.0, double.infinity);
      }
      final fixedDiscount = coupon.code?.toUpperCase() == 'PPCTODACORON'
          ? vehicle.baseFare ?? 0
          : coupon.validateDiscount(subtotal, coupon.discountValue);
      return (subtotal - fixedDiscount).clamp(0.0, double.infinity);
    } catch (_) {
      return subtotal;
    }
  }

  double get displayedOngoingOrderPayableFare {
    if (ongoingOrder?.usesBackendPartnerFare == true ||
        ongoingOrder?.hasLuggageFee == true) {
      return currentOngoingOrderPayableFare;
    }
    final overrideFare = _pendingOngoingOrderFareOverride;
    if (overrideFare != null && overrideFare > currentOngoingOrderPayableFare) {
      return overrideFare;
    }
    return currentOngoingOrderPayableFare;
  }

  double get displayedPendingDriverOngoingOrderFare {
    final submittedFare = _submittedBookingFare;
    if (submittedFare != null && submittedFare.orderId == ongoingOrder?.id) {
      final payableFare = currentOngoingOrderPayableFare;
      return payableFare >= submittedFare.amount
          ? payableFare
          : submittedFare.amount;
    }
    if (ongoingOrder == null ||
        ongoingOrder?.usesBackendPartnerFare == true ||
        ongoingOrder?.hasLuggageFee == true) {
      return displayedOngoingOrderPayableFare;
    }
    if (!_isPendingWithoutDriverFareOverrideStatus(ongoingOrder?.status)) {
      return displayedOngoingOrderPayableFare;
    }
    final pendingOverrideFare = _pendingStatusFareVisualOverride;
    if (pendingOverrideFare != null && pendingOverrideFare > 0) {
      final payableFare = displayedOngoingOrderPayableFare;
      return payableFare > pendingOverrideFare
          ? payableFare
          : pendingOverrideFare;
    }
    final bookingOverrideFare = _pendingBookingFareOverride;
    if (bookingOverrideFare != null && bookingOverrideFare > 0) {
      final payableFare = displayedOngoingOrderPayableFare;
      return payableFare > bookingOverrideFare
          ? payableFare
          : bookingOverrideFare;
    }
    final payableFare = displayedOngoingOrderPayableFare;
    if (payableFare > 0) {
      return payableFare;
    }
    final localTotal = total ?? 0;
    return localTotal;
  }

  bool _isPendingWithoutDriverFareOverrideStatus(String? status) {
    final normalized = _normalizeOrderStatus(status);
    return normalized == "pending" || normalized == "preparing";
  }

  bool get _hasAssignedOngoingDriver {
    final order = ongoingOrder;
    if (order == null) {
      return false;
    }
    if (order.driver != null) {
      return true;
    }
    final driverId = "${order.driverId ?? ""}".trim();
    return driverId.isNotEmpty && driverId.toLowerCase() != "null";
  }

  gmaps.LatLng? get _assignedDriverLatLngOrNull {
    if (!_hasAssignedOngoingDriver) {
      return null;
    }
    final syncedDriverLatLng = _latestSyncedDriverLatLng;
    if (syncedDriverLatLng != null &&
        (syncedDriverLatLng.lat != 0 || syncedDriverLatLng.lng != 0)) {
      return syncedDriverLatLng;
    }
    final orderDriverLatLng = ongoingOrder?.driverLatLng;
    if (orderDriverLatLng == null ||
        (orderDriverLatLng.lat == 0 && orderDriverLatLng.lng == 0)) {
      return null;
    }
    return orderDriverLatLng;
  }

  void _syncDriverDistantFareNotifier() {
    final nextFare = _driverDistantPayableFare;
    if (driverDistantFareNotifier.value == nextFare) {
      return;
    }
    driverDistantFareNotifier.value = nextFare;
  }

  double _resolvedDriverDistantPickupFee({
    Order? order,
  }) {
    final rawPickupFee = availableDriver?.pickupChargeFee ?? 0;
    if (rawPickupFee <= 0) {
      return 0;
    }
    final appliedPickupFee = rawPickupFee.ceilToDouble();
    return appliedPickupFee;
  }

  double _resolvedProviderStaffWholePesoDiscount({
    required double rawSubTotal,
  }) {
    if (!isBool(AuthService.currentUser?.isProvider) ||
        providerRiderTypeId != 8) {
      return discount ?? 0;
    }
    final coupon = providerStaffCoupon;
    if (coupon == null || rawSubTotal <= 0) {
      return 0;
    }
    try {
      final validatedDiscount = _resolveCouponDiscountAmount(
        coupon,
        rawSubTotal,
      );
      return _normalizeWholePeso(validatedDiscount);
    } catch (_) {
      return 0;
    }
  }

  double _resolveAcceptedDriverDistantBookingFare(double pickupFee) {
    if (pickupFee <= 0) {
      return 0;
    }
    if (isBool(AuthService.currentUser?.isProvider) &&
        providerRiderTypeId == 8) {
      final driverTotal = availableDriver?.total ?? 0;
      if (driverTotal > 0) {
        final acceptedFare = driverTotal +
            _partnerFee -
            _resolvedProviderStaffWholePesoDiscount(
              rawSubTotal: (selectedVehicle?.total ?? 0) + _partnerFee,
            );
        return acceptedFare > 0 ? acceptedFare : 0;
      }
    }
    return _driverDistantPayableFare + pickupFee;
  }

  void _applyPendingDriverDistantFareOverride() {
    if (ongoingOrder == null ||
        availableDriver == null ||
        ongoingOrder?.hasLuggageFee == true) {
      return;
    }
    final pickupFee = _resolvedDriverDistantPickupFee(
      order: ongoingOrder,
    );
    if (pickupFee <= 0) {
      return;
    }
    _pendingOngoingOrderFareOverride = _driverDistantDialogBaseFare + pickupFee;
    _applyPendingDriverDistantFareToOngoingOrder();
    notifyListeners();
  }

  @visibleForTesting
  Future<void> acceptDistantDriverForNewBooking(int offeredPaymentId) async {
    if (ongoingOrder != null || availableDriver == null) return;
    final pickupFee = _resolvedDriverDistantPickupFee();
    final acceptedFare = _resolveAcceptedDriverDistantBookingFare(pickupFee);
    final payable = isErrandsBooking
        ? _errandsFare(pickupFee: pickupFee)
        : acceptedFare > 0 ? acceptedFare : displayedPreBookingFare;
    if (!_validateBookingPayment(fare: payable, expectedId: offeredPaymentId)) {
      return;
    }
    if (acceptedFare > 0) {
      _applyAcceptedDriverFare(acceptedFare, pickupFee);
    }
    await placeNewOrder();
  }

  void _applyAcceptedDriverFare(double acceptedFare, double pickupFee) {
    _pendingStatusFareVisualOverride = isErrandsBooking ? null : acceptedFare;
    _acceptedErrandsPickupFee = pickupFee;
    _pendingBookingFareOverride = acceptedFare;
    total = acceptedFare;
    if (!isBool(AuthService.currentUser?.isProvider)) {
      // Keep the original quote available if the server rejects the promo.
      subTotal = acceptedFare;
    }
    syncTotalAmountNotifier();
    syncAutomaticPaymentMethodForCurrentBooking(notify: false);
    _syncDriverDistantFareNotifier();
    notifyListeners();
  }

  Future<void> _applyDriverAssignmentFromFirestore(String nextDriverId) async {
    final originalOrder = ongoingOrder;
    final parsedDriverId = int.tryParse(nextDriverId);
    if (parsedDriverId == null || ongoingOrder == null) {
      return;
    }
    if (ongoingOrder?.driverId != parsedDriverId) {
      bookingProbe(
        (p) => p.emit(
          TracePoint.assignmentChanged,
          order: ongoingOrder,
          target: parsedDriverId,
        ),
      );
      ongoingOrder?.driverId = parsedDriverId;
      notifyListeners();
    }
    if (ongoingOrder?.driver?.id == parsedDriverId) {
      return;
    }
    _latestSyncedDriverLatLng = null;
    driverPositionRotation = 0;

    try {
      final driver = await taxiRequest.getDriverInfo(parsedDriverId);
      if (disposed || !identical(originalOrder, ongoingOrder)) return;
      final currentOrderCode = (ongoingOrder?.code ?? "").trim();
      if (ongoingOrder == null ||
          currentOrderCode.isEmpty ||
          ongoingOrder?.driverId != parsedDriverId || driver.id != parsedDriverId) {
        return;
      }
      ongoingOrder?.driver = driver;
      ongoingOrder?.driverId = driver.id ?? parsedDriverId;
      _latestSyncedDriverLatLng = driver.latLng;
      driverPositionRotation = 0;
      notifyListeners();
    } catch (_) {}
  }

  void _reapplyPendingDriverDistantBookingFareOverride() {
    final overrideFare = _pendingBookingFareOverride;
    if (overrideFare == null) {
      return;
    }
    if (ongoingOrder != null) {
      _pendingBookingFareOverride = null;
      return;
    }
    if (overrideFare <= 0) {
      _pendingBookingFareOverride = null;
      return;
    }
    if ((total ?? 0) < overrideFare) {
      total = overrideFare;
    }
  }

  double get _resolvedBookingPayableFare {
    final fare = _pendingBookingFareOverride ??
        totalAmountNotifier.value ??
        total ??
        selectedVehicle?.total ??
        0.0;
    return isBool(AuthService.currentUser?.isProvider)
        ? _normalizeWholePeso(fare)
        : fare;
  }

  void _applyPendingDriverDistantFareToOngoingOrder() {
    final overrideFare = _pendingOngoingOrderFareOverride;
    if (ongoingOrder == null ||
        overrideFare == null ||
        ongoingOrder?.usesBackendPartnerFare == true) {
      return;
    }
    final hasOrderSubTotal = (ongoingOrder?.subTotal ?? 0) > 0;
    final guestMarkupAmount = ongoingOrder?.visibleProviderGuestMarkupAmount() ?? 0;
    final normalizedTotal = ongoingOrder?.taxiOrder?.partnerMarkupInTotal == true || hasOrderSubTotal
        ? overrideFare
        : guestMarkupAmount > 0
            ? overrideFare - guestMarkupAmount
            : overrideFare;
    if (normalizedTotal <= 0) {
      return;
    }
    if ((ongoingOrder?.total ?? 0) < normalizedTotal) {
      ongoingOrder?.total = normalizedTotal;
    }
  }

  void _reconcilePendingOngoingOrderFareOverride() {
    final overrideFare = _pendingOngoingOrderFareOverride;
    if (overrideFare == null) {
      return;
    }
    if (ongoingOrder == null ||
        (ongoingOrder?.status ?? "").trim().toLowerCase() == "cancelled") {
      _pendingOngoingOrderFareOverride = null;
      return;
    }
    if (ongoingOrder?.driver == null &&
        _isPendingWithoutDriverFareOverrideStatus(ongoingOrder?.status)) {
      return;
    }
    if (currentOngoingOrderPayableFare >= overrideFare) {
      _pendingOngoingOrderFareOverride = null;
    }
  }

  void _reconcilePendingStatusFareVisualOverride() {
    final overrideFare = _pendingStatusFareVisualOverride;
    if (overrideFare == null) {
      return;
    }
    if (ongoingOrder == null ||
        !_isPendingWithoutDriverFareOverrideStatus(ongoingOrder?.status)) {
      _pendingStatusFareVisualOverride = null;
      return;
    }
    if (displayedOngoingOrderPayableFare >= overrideFare) {
      _pendingStatusFareVisualOverride = null;
    }
  }

  bool get canOpenCancelFlow =>
      canCancelWithAcceptedRequest ||
      canCancelAfterWaitWithoutDriverChat ||
      canRebookAfterWaitWithoutDriverChat;

  String get bookingActionLabel {
    if (isOngoingOrderStatusUncertain) return 'CANCEL';
    final status = (ongoingOrder?.status ?? '').trim().toLowerCase();
    if (ongoingOrder == null || status == 'cancelled') return 'BOOK';
    if (status == 'enroute' || status == 'delivered') return 'REPORT';
    return 'CANCEL';
  }

  bool get shouldShowActiveCancelAction {
    if (ongoingOrder == null || isOngoingOrderStatusUncertain) {
      return false;
    }
    final status = _normalizeOrderStatus(ongoingOrder?.status);
    return (status == "pending" ||
            status == "preparing" ||
            status == "ready") &&
        canOpenCancelFlow;
  }

  bool get isOngoingOrderStatusUncertain {
    if (bookingUnverified || isResolvingInitialOngoingOrder) {
      return true;
    }
    if (ongoingOrder == null) {
      return false;
    }
    final code = (ongoingOrder?.code ?? "").trim();
    final status = (ongoingOrder?.status ?? "").trim().toLowerCase();
    final hasStableOrderIdentity = code.isNotEmpty;
    final hasStableStatus = status.isNotEmpty && status != "null";
    if (!hasHydratedOngoingOrderMeta) {
      return !(hasStableOrderIdentity && hasStableStatus);
    }
    return status.isEmpty || status == "null";
  }

  @override
  bool get shouldSkipInitialMapCameraMove =>
      isResolvingInitialOngoingOrder || ongoingOrder != null;

  @override
  bool get shouldAutoFitMapToRoute => !_isDraggingOngoingMap;

  void setDraggingOngoingMap(bool value) {
    if (_isDraggingOngoingMap == value) {
      return;
    }
    _isDraggingOngoingMap = value;
  }

  Future<void> ensureInitialOngoingOrderLoaded({
    bool forceRefresh = false,
  }) async {
    if (!AuthService.isLoggedIn()) {
      return;
    }
    if (isResolvingInitialOngoingOrder && _initialOngoingOrderFuture != null) {
      await _initialOngoingOrderFuture;
      return;
    }
    final hasOngoingOrder = ongoingOrder != null;
    if (forceRefresh ||
        (!hasOngoingOrder && _initialOngoingOrderFuture != null)) {
      _initialOngoingOrderFuture = null;
    }
    _initialOngoingOrderFuture ??= _resolveInitialOngoingOrder();
    await _initialOngoingOrderFuture;
    if (ongoingOrder != null && orderUpdateStream == null) {
      await startHandlingOngoingOrder(forceStop: true);
    }
  }

  Future<void> _resolveInitialOngoingOrder() async {
    isResolvingInitialOngoingOrder = true;
    notifyListeners();
    try {
      await getOngoingOrder();
    } finally {
      isResolvingInitialOngoingOrder = false;
      if (ongoingOrder == null) {
        startInitialMapCameraMoveIfNeeded();
      }
      notifyListeners();
    }
  }

  initialise() async {
    _activeHome = this;
    if (!_homeReady) {
      ConnectionBannerService.connectionLost.addListener(_onConnectionChange);
      _homeReady = true;
    }
    notifyListeners();
    if (AuthService.isLoggedIn()) {
      if (ongoingOrder == null) {
        ensureInitialOngoingOrderLoaded();
      }
      await LoadViewModel().getLoadBalance();
      syncAutomaticPaymentMethodForCurrentBooking();
      startListeningToUser();
      unawaited(_refreshBackendPartnerMarkup());
    }
    notifyListeners();
  }

  @override
  Future<void> recenterHomeMap({
    gmaps.LatLng? fallbackTarget,
    bool allowSinglePointFit = true,
  }) async {
    cancelPendingCameraMove();
    setDraggingOngoingMap(false);
    final status = (ongoingOrder?.status ?? "").toLowerCase();
    final pickupLatLng = ongoingOrder?.taxiOrder?.pickupLatLng;
    final dropoffLatLng = ongoingOrder?.taxiOrder?.dropoffLatLng;
    final driverLatLng = _assignedDriverLatLngOrNull;

    if (ongoingOrder != null &&
        status != "cancelled" &&
        status != "delivered" &&
        pickupLatLng != null) {
      if (_fitOngoingOrderBoundsByStatus(
        status: status,
        pickupLatLng: pickupLatLng,
        dropoffLatLng: dropoffLatLng,
        driverLatLng: driverLatLng,
      )) {
        return;
      }
    }

    final hasPickupOnlySelection = ongoingOrder == null &&
        pickupAddress != null &&
        dropoffAddress == null &&
        fallbackTarget == null;
    final effectiveAllowSinglePointFit =
        hasPickupOnlySelection ? false : allowSinglePointFit;

    await super.recenterHomeMap(
      fallbackTarget: fallbackTarget,
      allowSinglePointFit: effectiveAllowSinglePointFit,
    );
  }

  bool _fitOngoingOrderBoundsByStatus({
    required String status,
    required gmaps.LatLng pickupLatLng,
    gmaps.LatLng? dropoffLatLng,
    gmaps.LatLng? driverLatLng,
    EdgeInsets? padding,
  }) {
    final controller = map;
    if (controller == null) {
      return false;
    }
    final effectivePadding = padding ?? routeBoundsPadding;

    final points = <gmaps.LatLng>[];
    if ((status == "pending" || status == "preparing" || status == "ready") &&
        driverLatLng != null) {
      points.add(driverLatLng);
      points.add(pickupLatLng);
    } else if (status == "enroute" && dropoffLatLng != null) {
      points.add(pickupLatLng);
      points.add(dropoffLatLng);
    } else {
      if (pickupLatLng.lat != 0 || pickupLatLng.lng != 0) {
        points.add(pickupLatLng);
      }
      if (dropoffLatLng != null &&
          (dropoffLatLng.lat != 0 || dropoffLatLng.lng != 0)) {
        points.add(dropoffLatLng);
      }
      if (driverLatLng != null &&
          (driverLatLng.lat != 0 || driverLatLng.lng != 0)) {
        points.add(driverLatLng);
      }
    }

    final uniquePoints = <String, gmaps.LatLng>{};
    for (final point in points) {
      uniquePoints["${point.lat},${point.lng}"] = point;
    }
    final targetPoints = uniquePoints.values.toList();
    if (targetPoints.isEmpty) {
      return false;
    }

    ignoreCameraMovesFor(
      const Duration(milliseconds: 1200),
    );
    if (targetPoints.length == 1) {
      controller.recenter(
        targetPoints.first,
        zoom: 16,
      );
    } else {
      controller.fitToCoordinates(
        targetPoints,
        padding: effectivePadding,
      );
    }
    return true;
  }

  void _centerOngoingOrderForStatusChange() {
    final order = ongoingOrder;
    final pickupLatLng = order?.taxiOrder?.pickupLatLng;
    if (order == null || pickupLatLng == null) {
      return;
    }
    setDraggingOngoingMap(false);
    _fitOngoingOrderBoundsByStatus(
      status: (order.status ?? "").toLowerCase(),
      pickupLatLng: pickupLatLng,
      dropoffLatLng: order.taxiOrder?.dropoffLatLng,
      driverLatLng: _assignedDriverLatLngOrNull,
      padding: routeBoundsPadding,
    );
  }

  Future<void> _resetAndRedrawMapForDriverChange({
    bool forceStop = false,
  }) async {
    clearGMapDetails();
    lastStatus = null;
    _latestSyncedDriverLatLng = null;
    driverPositionRotation = 0;
    notifyListeners();
    await loadUIByOngoingOrderStatus(
      forceStop: forceStop,
      forceRedraw: true,
    );
  }

  void resetUnavailableLocationState() {
    resetManualPaymentMethodOverride();
    clearGMapDetails();
    pickupAddress = null;
    dropoffAddress = null;
    selectedVehicle = null;
    vehicleTypes = [];
    resetRoutePromos();
    total = 0;
    subTotal = 0;
    discount = 0;
    syncTotalAmountNotifier();
    _syncDriverDistantFareNotifier();
    locUnavailable = false;
    clearPickupDisplayState();
    restorePickupDisplay();
    notifyListeners();
  }

  Future<void> _showDriverDistantDialog({
    VoidCallback? onAccept,
  }) async {
    if (availableDriver == null || total == null) {
      return;
    }
    _syncDriverDistantFareNotifier();
    final displayedPickupFee = _resolvedDriverDistantPickupFee(
      order: ongoingOrder,
    );
    final displayedBaseFare = _resolvedDriverDistantDialogBaseFare();
    final isNewErrandsBooking = ongoingOrder == null && isErrandsBooking;
    final offeredPromo = _promoGeneration;
    final offeredRoute = _routeGeneration;
    final offeredPaymentId = paymentId;
    final offeredUser = AuthService.currentUser?.id;
    final offeredDriver = availableDriver;

    Future<void> accept() async {
      if (disposed ||
          offeredUser != AuthService.currentUser?.id ||
          offeredDriver != availableDriver) {
        return;
      }
      if (onAccept != null) {
        _applyPendingDriverDistantFareOverride();
        onAccept();
        return;
      }
      if (ongoingOrder != null || offeredRoute != _routeGeneration ||
          offeredPromo != _promoGeneration || !_promoReadyForBooking()) {
        return;
      }
      await acceptDistantDriverForNewBooking(offeredPaymentId);
    }

    await AlertService().showDriverDistantDialog(
      availableDriver: availableDriver!,
      totalAmountListenable: driverDistantFareNotifier,
      originalFare: isNewErrandsBooking ? _errandsFare() : displayedBaseFare,
      newBaseFare: isNewErrandsBooking
          ? _errandsFare(pickupFee: displayedPickupFee) - displayedPickupFee
          : displayedBaseFare,
      displayedPickupFee: displayedPickupFee,
      isFareEstimate: isNewErrandsBooking && usesEstimatedErrandsFee,
      onAccept: accept,
      paymentError: onAccept == null && ongoingOrder == null
          ? (fare) => _bookingPaymentError(fare, offeredPaymentId)
          : null,
    );
  }

  Future<void> _restoreCancelledBookingRoutePreview() async {
    final pickup = pickupAddress;
    final dropoff = dropoffAddress;
    if (pickup == null || dropoff == null) return;
    await previewSelectedRouteOnHome(
      pickup: pickup, dropoff: dropoff, forcePromoCheck: true,
    );
  }

  Future<void> _showTerminalOrderDialogOnce({
    required Order? order,
    required String terminalDialogType,
    required String reason,
  }) async {
    final resolvedOrderId = order?.id ?? bookingId;
    final dialogKey = "$resolvedOrderId|$terminalDialogType";
    if (_lastShownTerminalOrderDialogKey == dialogKey ||
        _isShowingTerminalOrderDialog) {
      return;
    }

    _lastShownTerminalOrderDialogKey = dialogKey;
    _isShowingTerminalOrderDialog = true;

    if (!isChatViewOpen) {
      Get.until((route) => route.isFirst);
    }

    try {
      await AlertService().showAppAlert(
        dismissible: false,
        title: "Booking ${reason == "pass" ? "Passed" : "Cancelled"}",
        asset: reason == "pass" ? AppLotties.success : AppLotties.error,
        content:
            "Your booking has been ${reason == "pass" ? "passed" : "cancelled"}",
        confirmAction: () async {
          Navigator.of(Get.context!, rootNavigator: true).pop();
          if (isChatViewOpen) {
            Future.microtask(() {
              Navigator.of(Get.context!, rootNavigator: true).popUntil(
                (route) => route.isFirst,
              );
            });
          }
        },
      );
    } finally {
      _isShowingTerminalOrderDialog = false;
    }
  }

  Future<void> _handleCancelledOrderState(
    Order? cancelledOrder,
  ) async {
    if (_isHandlingCancelledOrderTransition) {
      return;
    }
    _isHandlingCancelledOrderTransition = true;

    final reason = (cancelledOrder?.reason ?? "").toLowerCase();
    final shouldRestorePreview = reason != "rebook";
    final shouldShowAlert = reason != "rebook";

    try {
      if (shouldShowAlert) {
        await _showTerminalOrderDialogOnce(
          order: cancelledOrder,
          terminalDialogType: reason == "pass" ? "passed" : "cancelled",
          reason: reason,
        );
      }

      cHeaders = null;
      BookingDiagnostics.instance.log(
        BookingEvent.bookingRemoved,
        order: ongoingOrder,
        reason: BookingReason.cancelled,
      );
      ongoingOrder = null;
      bookingId = 0;
      snackShown = true;
      notifyListeners();
      stopAllListeners();

      if (shouldRestorePreview) {
        await _restoreCancelledBookingRoutePreview();
      }
    } finally {
      _isHandlingCancelledOrderTransition = false;
    }
  }

  double _normalizeWholePeso(double value) {
    return ((value * 100).round() / 100).floorToDouble();
  }

  double get _partnerFee => selectedVehicle?.partnerFee ?? 0.0;

  ({String title, String subtitle}) homeBookingLabels(
    VehicleType vehicle,
    ServiceOption service,
  ) {
    if (!AuthService.inReviewMode()) {
      return (title: service.label, subtitle: service.subtitle);
    }
    final seats = vehicle.maxSeat;
    return (
      title: capitalizeWords(vehicle.name, alt: 'Tricycle'),
      subtitle: seats == null ? '' : '$seats Seater',
    );
  }

  bool get canOpenServices =>
      ongoingOrder == null && !AuthService.inReviewMode();

  String get paymentMethodLabel => paymentId == 1 ? "Cash" : "Load";

  bool get promoRetryPending => _routePromoCode != null && !_staffSelected;

  String get promoSelectionLabel {
    if (checkingPromo) return 'Checking…';
    if (promoRetryPending) return 'Retry promo';
    if (isBool(AuthService.currentUser?.isProvider)) {
      return providerRiderTypeId == 8 ? "Staff" : "Guest";
    }
    final coupon = appliedCoupon;
    if (coupon == null) {
      return "Code";
    }
    if (coupon.usesPercentageDiscount) {
      return "${coupon.discountValue.toStringAsFixed(0)}% OFF";
    }
    if (coupon.discountValue > 0) {
      return "Promo On";
    }
    final code = (coupon.code ?? "").trim();
    return code.isEmpty ? "Promo On" : code.toUpperCase();
  }

  void applyPaymentMethodSelection(int nextPaymentId) {
    bookingProbe(
      (p) => p.emit(TracePoint.paymentSelected, order: ongoingOrder),
    );
    if (isBool(AuthService.currentUser?.isProvider)) {
      syncProviderPaymentMode();
      notifyListeners();
      return;
    }
    _manualPaymentFor = (AuthService.currentUser?.id, _trip);
    if (paymentId == nextPaymentId) {
      return;
    }
    paymentId = nextPaymentId;
    calculateTotalAmount();
  }

  bool syncAutomaticPaymentMethodForCurrentBooking({
    bool notify = true,
  }) {
    if (!AuthService.isLoggedIn() ||
        isBool(AuthService.currentUser?.isProvider) ||
        ongoingOrder != null ||
        pickupAddress == null ||
        dropoffAddress == null ||
        selectedVehicle == null) {
      return false;
    }

    if (_manualPaymentFor == (AuthService.currentUser?.id, _trip)) {
      return false;
    }

    final bookingFare = isErrandsBooking
        ? displayedPreBookingFare
        : _resolvedBookingPayableFare;
    if (bookingFare <= 0) {
      return false;
    }

    final availableLoad = gLoad?.balance ?? 0;
    final nextPaymentId = availableLoad >= bookingFare ? 8 : 1;
    if (paymentId == nextPaymentId) {
      return false;
    }

    paymentId = nextPaymentId;
    if (notify) {
      notifyListeners();
    }
    return true;
  }

  void resetManualPaymentMethodOverride() {
    _manualPaymentFor = null;
  }

  int _promoGeneration = 0;
  int _routeGeneration = 0;
  bool checkingPromo = false;
  bool Function()? _activePromoDialog;

  void cancelDismissedPromoCheck() {
    if (disposed || _activePromoDialog?.call() != false) return;
    _promoGeneration++;
    _activePromoDialog = null;
    checkingPromo = false;
    notifyListeners();
  }

  String? _routePromoCode;
  CouponTrip? _verifiedTrip;
  int? _promoUserId;
  bool get _staffSelected =>
      isBool(AuthService.currentUser?.isProvider) && providerRiderTypeId == 8;

  CouponTrip? get _trip {
    final pickup = pickupAddress?.coordinates;
    final dropoff = dropoffAddress?.coordinates;
    if (pickup == null || dropoff == null) return null;
    return (
      pickupLat: pickup.latitude,
      pickupLng: pickup.longitude,
      dropoffLat: dropoff.latitude,
      dropoffLng: dropoff.longitude
    );
  }

  void _invalidatePromo() {
    _promoGeneration++;
    _activePromoDialog = null;
    checkingPromo = false;
    appliedCoupon = null;
    providerStaffCoupon = null;
    _verifiedTrip = null;
    _routePromoCode = null;
    _promoUserId = null;
  }

  void resetRoutePromos() {
    _routeGeneration++;
    isPreparing = false;
    _invalidatePromo();
    promoCodeTEC.clear();
    _pendingBookingFareOverride = null;
    _pendingStatusFareVisualOverride = null;
  }

  void clearAppliedPromo() {
    _pendingBookingFareOverride = null;
    _pendingStatusFareVisualOverride = null;
    _invalidatePromo();
    promoCodeTEC.clear();
    calculateTotalAmount();
  }

  // A delayed response belongs only to the exact route, account and selection
  // that requested it. Dismissing a dialog also invalidates its result.
  Future<Coupon?> applyPromoCode(
    String rawCode, {
    bool staff = false,
    bool Function()? stillOpen,
    bool rechecking = false,
  }) async {
    if (checkingPromo || (isPreparing && !rechecking)) {
      throw 'Please wait for the current trip check to finish.';
    }
    final code = rawCode.trim();
    if (code.isEmpty) throw 'Please enter a promo code';
    final trip = _trip;
    if (trip == null || !trip.isUsable) {
      throw 'Please confirm your pickup and drop-off.';
    }
    if (locUnavailable ||
        selectedVehicle == null ||
        (travelTime(selectedVehicle?.kmDistance ?? 0) == '0 secs' &&
            !AuthService.inReviewMode())) {
      throw 'Please select an available trip first.';
    }
    final provider = isBool(AuthService.currentUser?.isProvider);
    if (staff != provider || (staff && (!_staffSelected || code != 'STAFF'))) {
      throw 'Promo codes are not available for this booking.';
    }
    final userId = AuthService.currentUser?.id;
    final request = ++_promoGeneration;
    bool current() =>
        !disposed &&
        request == _promoGeneration &&
        userId == AuthService.currentUser?.id &&
        trip == _trip &&
        provider == isBool(AuthService.currentUser?.isProvider) &&
        _staffSelected == staff &&
        (stillOpen?.call() ?? true);
    _activePromoDialog = stillOpen;
    checkingPromo = true;
    notifyListeners();
    try {
      final coupon = await taxiRequest.coupon(code, trip: trip);
      if (!current()) return null;
      if (coupon.isActive != true) throw 'Promo is inactive';
      if ((coupon.useLeft ?? 0) <= 0) throw 'Promo use limit exceeded';
      if (coupon.isExpired) throw 'Promo has expired';
      final amount = (selectedVehicle?.total ?? 0) +
          (staff
              ? _partnerFee
              : isErrandsBooking
                  ? _errandsLuggageFee
                  : 0);
      if (amount > 0) _resolveCouponDiscountAmount(coupon, amount);
      _verifiedTrip = trip;
      _promoUserId = userId;
      _routePromoCode = null;
      if (staff) {
        providerStaffCoupon = coupon;
      } else {
        appliedCoupon = coupon;
        promoCodeTEC.text = code.toUpperCase();
      }
      calculateTotalAmount(notify: false);
      return coupon;
    } catch (error) {
      if (!current()) return null;
      if (error is CouponCheckException && error.status == 400) {
        _routePromoCode = null;
        _verifiedTrip = null;
        if (staff) {
          providerStaffCoupon = null;
        } else {
          appliedCoupon = null;
          if (rechecking) promoCodeTEC.clear();
        }
        calculateTotalAmount(notify: false);
      }
      rethrow;
    } finally {
      if (!disposed && request == _promoGeneration) {
        _activePromoDialog = null;
        checkingPromo = false;
        notifyListeners();
      }
    }
  }

  Future<void> _recheckPromo(String code, {required bool staff}) async {
    try {
      await applyPromoCode(code, staff: staff, rechecking: true);
    } catch (error) {
      if (disposed) return;
      final retry = error is! String &&
          (error is! CouponCheckException || error.status != 400);
      if (!retry) {
        _routePromoCode = null;
        if (!staff) promoCodeTEC.clear();
      }
      showError(error);
    }
  }

  bool _promoReadyForBooking() {
    if (checkingPromo || isPreparing) {
      showError('Please wait while we check your trip.');
      return false;
    }
    final coupon = _staffSelected ? providerStaffCoupon : appliedCoupon;
    if (promoRetryPending) {
      showError('Tap Retry promo to retry or continue without the discount.');
      return false;
    }
    if (coupon == null && !_staffSelected) return true;
    if (coupon != null &&
        coupon.isValid &&
        _verifiedTrip != null &&
        _verifiedTrip == _trip &&
        _promoUserId == AuthService.currentUser?.id) {
      return true;
    }
    _invalidatePromo();
    _pendingBookingFareOverride = null;
    _pendingStatusFareVisualOverride = null;
    calculateTotalAmount();
    showError(_staffSelected
        ? 'Tap Staff to verify your promo before booking.'
        : 'Please check your promo and confirm the updated fare before booking.');
    return false;
  }

  double _resolveCouponDiscountAmount(
    Coupon coupon,
    double rawSubTotal,
  ) {
    final rawDiscount = coupon.usesPercentageDiscount
        ? rawSubTotal * (coupon.discountValue / 100)
        : coupon.discountValue;
    return coupon.validateDiscount(rawSubTotal, rawDiscount);
  }

  calculateTotalAmount({
    bool notify = true,
  }) {
    final rawSubTotal = selectedVehicle?.total ?? 0;
    final subTotalWithPartnerFee = rawSubTotal + _partnerFee;
    if (isBool(AuthService.currentUser?.isProvider)) {
      subTotal = subTotalWithPartnerFee;
      if (providerRiderTypeId == 8) {
        discount = _resolvedProviderStaffWholePesoDiscount(
          rawSubTotal: subTotalWithPartnerFee,
        ).clamp(0.0, subTotalWithPartnerFee).toDouble();
        total = subTotalWithPartnerFee - discount!;
      } else {
        discount = 0;
        total = subTotalWithPartnerFee + providerMarkupAmount;
      }
    } else {
      subTotal = rawSubTotal;
      var nextDiscount = 0.0;
      final coupon = appliedCoupon;
      if (rawSubTotal <= 0) {
        discount = 0;
        total = 0;
        _reapplyPendingDriverDistantBookingFareOverride();
        syncTotalAmountNotifier();
        _syncDriverDistantFareNotifier();
        if (notify) {
          notifyListeners();
        }
        return;
      }
      if (coupon != null) {
        try {
          final rawDiscount = coupon.usesPercentageDiscount
              ? rawSubTotal * (coupon.discountValue / 100)
              : coupon.discountValue;
          final eligibleSubtotal = rawSubTotal +
              (isErrandsBooking ? _errandsLuggageFee : 0);
          nextDiscount = coupon.validateDiscount(eligibleSubtotal, rawDiscount)
              .clamp(0.0, eligibleSubtotal).toDouble();
        } catch (_) {
          appliedCoupon = null;
          promoCodeTEC.clear();
          nextDiscount = 0.0;
        }
      }
      discount = nextDiscount;
      total = rawSubTotal - nextDiscount;
      if ((total ?? 0) < 0) {
        total = 0;
      }
    }
    _reapplyPendingDriverDistantBookingFareOverride();
    syncTotalAmountNotifier();
    syncAutomaticPaymentMethodForCurrentBooking(notify: false);
    _syncDriverDistantFareNotifier();
    if (notify) {
      notifyListeners();
    }
  }

  double get providerMarkupAmount {
    final quotedMarkup = selectedVehicle?.partnerMarkupAmount;
    if (quotedMarkup != null) return quotedMarkup;
    final value = _backendPartnerMarkup?["markup_amount"] ?? 0;
    if (value is num) {
      return value.toDouble();
    }
    return double.tryParse("$value") ?? 0;
  }

  Map<String, dynamic>? _backendPartnerMarkup;
  int _partnerMarkupRequest = 0;

  Future<void> _refreshBackendPartnerMarkup() async {
    final userId = AuthService.currentUser?.id;
    if (userId == null) return;
    final request = ++_partnerMarkupRequest;
    try {
      final data = await LoadRequest().bookingMarkup(perPage: 1);
      final currentUser = AuthService.currentUser;
      if (disposed ||
          request != _partnerMarkupRequest ||
          currentUser?.id != userId) {
        return;
      }

      final previousMarkup = providerMarkupAmount;
      final previousPaymentId = paymentId;
      final wasProvider = isBool(currentUser?.isProvider);
      final status = data["is_provider"];
      if (currentUser != null && status is bool) {
        final brand = data["brand"] as String?;
        if (currentUser.rawIsProvider != status || currentUser.partnerName != brand) {
          await AuthService().saveUserToStorage(jsonEncode({
            ...currentUser.toJson(),
            "is_provider": status,
            "partner_name": brand,
          }));
          if (disposed ||
              request != _partnerMarkupRequest ||
              AuthService.currentUser?.id != userId) {
            return;
          }
        }
      }

      _backendPartnerMarkup = data["partner"] as Map<String, dynamic>?;
      final isProvider = isBool(AuthService.currentUser?.isProvider);
      if (wasProvider != isProvider) {
        showAnalytics = false;
        clearAppliedPromo();
      }
      syncProviderPaymentMode();
      if (paymentId == previousPaymentId &&
          selectedVehicle != null &&
          (wasProvider != isProvider ||
              (previousMarkup - providerMarkupAmount).abs() > 0.0001)) {
        calculateTotalAmount(notify: false);
      } else {
        _syncDriverDistantFareNotifier();
      }
      notifyListeners();
    } catch (_) {
      // Keep the last balance while the backend is unavailable.
    }
  }

  double get providerTodayAmount => _providerEarnings("today_amount");

  double get providerMonthAmount => _providerEarnings("month_amount");

  double get providerTotalAmount => _providerEarnings("total_amount");

  double _providerEarnings(String field) =>
      (_backendPartnerMarkup?[field] as num?)?.toDouble() ?? 0;

  String get providerPaymentMode {
    final paymentMode = _backendPartnerMarkup?["payment_mode"];
    final normalizedMode = paymentMode?.toString().toLowerCase();
    return switch (normalizedMode) {
      "cash" => "cash",
      "wallet" || "load" => "load",
      _ => "",
    };
  }

  int? get providerPaymentId =>
      (_backendPartnerMarkup?["payment_method_id"] as num?)?.toInt();

  void syncProviderPaymentMode() {
    if (!isBool(AuthService.currentUser?.isProvider)) {
      syncAutomaticPaymentMethodForCurrentBooking();
      return;
    }
    final nextPaymentId = providerPaymentId;
    if (nextPaymentId == null || paymentId == nextPaymentId) {
      return;
    }
    paymentId = nextPaymentId;
    if (selectedVehicle != null) {
      calculateTotalAmount();
    }
  }

  void setProviderRiderType(int riderTypeId) {
    if (!isBool(AuthService.currentUser?.isProvider) ||
        providerRiderTypeId == riderTypeId) {
      return;
    }
    _invalidatePromo();
    providerRiderTypeId = riderTypeId;
    calculateTotalAmount();
  }

  Future<void> selectProviderStaffRiderType() async {
    if (!isBool(AuthService.currentUser?.isProvider)) {
      return;
    }
    if (checkingPromo || isPreparing) return;
    setProviderRiderType(8);
    if (_trip == null || selectedVehicle == null) return;
    if (_verifiedTrip == _trip && providerStaffCoupon?.isValid == true &&
        _promoUserId == AuthService.currentUser?.id) {
      return;
    }
    _invalidatePromo();
    calculateTotalAmount();
    await _recheckPromo('STAFF', staff: true);
  }

  changeSelectedVehicle(VehicleType vehicleType) {
    if (vehicleTypes.isNotEmpty) {
      selectedVehicle = vehicleTypes.firstWhere(
        (vType) => vType.name == vehicleType.name,
      );
    }
    calculateTotalAmount();
  }

  @override
  Future<void> addressSelected(Address address, {bool animate = false}) async {
    final previous = _trip;
    await super.addressSelected(address, animate: animate);
    final pickup = pickupAddress;
    final dropoff = dropoffAddress;
    if (disposed || ongoingOrder != null || pickup == null || dropoff == null ||
        isBool(AuthService.currentUser?.isProvider) ||
        (previous == _trip && (selectedVehicle != null || isPreparing))) {
      return;
    }
    await previewSelectedRouteOnHome(pickup: pickup, dropoff: dropoff);
  }

  Future<void> previewSelectedRouteOnHome({
    required Address pickup,
    required Address dropoff,
    bool animateMap = true,
    bool forcePromoCheck = false,
  }) async {
    cancelPendingCameraMove();
    final generation = ++_routeGeneration;
    pickupAddress = pickup;
    dropoffAddress = dropoff;
    final trip = _trip!;
    final userId = AuthService.currentUser?.id;
    if (_manualPaymentFor != (userId, trip)) resetManualPaymentMethodOverride();
    final staff = _staffSelected;
    final code = staff
        ? 'STAFF'
        : _promoUserId == userId
            ? appliedCoupon?.code ?? _routePromoCode
            : null;
    final needsCheck = forcePromoCheck ||
        trip != _verifiedTrip ||
        _promoUserId != userId ||
        (staff ? providerStaffCoupon : appliedCoupon)?.isValid != true;
    if (needsCheck) {
      if (_promoUserId != userId) promoCodeTEC.clear();
      _invalidatePromo();
      _routePromoCode = code;
      _promoUserId = userId;
      if (!staff && code != null) promoCodeTEC.text = code;
    }
    final promoGeneration = _promoGeneration;
    bool current() =>
        !disposed &&
        generation == _routeGeneration &&
        trip == _trip &&
        userId == AuthService.currentUser?.id;
    _pendingBookingFareOverride = null;
    _pendingStatusFareVisualOverride = null;
    isPreparing = true;
    selectedVehicle = null;
    vehicleTypes = [];
    total = 0;
    subTotal = 0;
    discount = 0;
    syncTotalAmountNotifier();
    _syncDriverDistantFareNotifier();
    notifyListeners();
    Future<void> loadPricing() async {
      final availability = await taxiRequest.locationAvailableRequest(
          trip.pickupLat, trip.pickupLng);
      if (!current()) return;
      locUnavailable = !availability.allGood && !AuthService.inReviewMode();
      if (locUnavailable) return;
      final options =
          await taxiRequest.vehicleTypesPricingRequest(pickup, dropoff);
      if (!current() || options.isEmpty) return;
      vehicleTypes = options;
      changeSelectedVehicle(options.firstWhere(
        (type) => type.slug == 'tricycle',
        orElse: () => options.first,
      ));
      if (needsCheck &&
          code != null &&
          promoGeneration == _promoGeneration &&
          current() &&
          staff == _staffSelected) {
        await _recheckPromo(code, staff: staff);
      }
    }

    try {
      if (!trip.isUsable) {
        _invalidatePromo();
        promoCodeTEC.clear();
        showError('Please confirm your pickup and drop-off.');
        return;
      }
      await Future.wait([
        loadPricing(),
        drawDropPolyLines('pickup-dropoff', pickup.latLng, dropoff.latLng, null,
            autoFitMap: true, autoFitAnimated: animateMap),
      ]);
      if (!current()) return;
      fitCurrentRouteBounds(
        padding: routeBoundsPadding,
        animated: animateMap,
        allowSinglePointFit: false,
      );
    } catch (error) {
      if (current()) showError(error);
    } finally {
      if (!disposed && generation == _routeGeneration) {
        isPreparing = false;
        notifyListeners();
      }
    }
  }

  int _refreshVersion = 0;

  getOngoingOrder({
    BookingChatHint? chatHint,
    bool refresh = false,
    bool showSnack = false,
    bool forceStop = false,
    String? signalReason,
  }) async {
    if (chatHint != null && (!_canRecoverChat || _chatReadBusy)) return;
    final chatToken = chatHint == null ? null : AuthService.bearerToken;
    final trace = BookingDiagnostics.instance.nextRequest();
    final actor = AuthService.currentUser?.id;
    final beforeRefresh = ongoingOrder;
    BookingDiagnostics.instance.log(
      BookingEvent.refreshRequested,
      order: beforeRefresh,
      request: trace,
      reason: refresh ? BookingReason.manual : BookingReason.automatic,
    );

    final previousOrder = ongoingOrder;
    final version = ++_refreshVersion;
    bool superseded(Order? expected) {
      if (!disposed && version == _refreshVersion && actor == AuthService.currentUser?.id &&
          identical(expected, ongoingOrder)) { return false; }
      bookingProbe((p) => p.emit(TracePoint.lateResult, order: expected, flag: true));
      return true;
    }
    if (chatHint == null) setBusyForObject(previousOrder, true);
    if (refresh) {
      lastStatus = null;
      notifyListeners();
    }
    final previousOrderCode = ongoingOrder?.code?.trim() ?? "";
    final previousOrderStatus = _normalizeOrderStatus(ongoingOrder?.status);
    final previousDriverId = ongoingOrder?.driverId ?? ongoingOrder?.driver?.id;
    final previousUserSeen = userSeen;
    final previousDriverMessage = dvrMessage;
    final previousCancelRequestStatus = cancelRequestStatus;
    final previousHydratedOrderMeta = hasHydratedOngoingOrderMeta;
    final pendingStatusFareVisualOverride =
        isErrandsBooking ? null : _pendingStatusFareVisualOverride;
    final pendingBookingFareOverride =
        isErrandsBooking ? null : _pendingBookingFareOverride;
    final hadExistingOngoingOrder = ongoingOrder != null;
    try {
      if (signalReason == "completed_status_detected" ||
          signalReason == "completed_status_detected_delayed") {
        if (await _restoreCompletedReceiptOrderForCurrentBooking(
          requireFresh: true,
        )) {
          _verification.reset();
          cHeaders = null;
          stopAllListeners();
          unawaited(_refreshBackendPartnerMarkup());
          notifyListeners();
        }
        return;
      }
      _currentReads++;
      final Order? fetchedOngoingOrder;
      try {
        fetchedOngoingOrder = await taxiRequest.ongoingOrderRequest();
      } finally {
        _currentReads--;
      }
      if (superseded(previousOrder)) return;
      if (chatHint != null && (!_canRecoverChat || chatToken != AuthService.bearerToken ||
            WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed ||
          fetchedOngoingOrder == null || fetchedOngoingOrder.taxiOrder == null || actor == null ||
          (fetchedOngoingOrder.userId ?? fetchedOngoingOrder.user?.id) != actor ||
          (fetchedOngoingOrder.user?.id ?? actor) != actor ||
          !chatHint.matches(fetchedOngoingOrder.id, fetchedOngoingOrder.code,
              _statusProgressRank(fetchedOngoingOrder.status)))) { return; }
      final liveStatus = _normalizeOrderStatus(previousOrder?.status);
      final liveDriver = previousOrder?.driverId ?? previousOrder?.driver?.id;
      final fetchedDriver = fetchedOngoingOrder?.driverId ?? fetchedOngoingOrder?.driver?.id;
      if (previousOrder != null &&
          (previousOrderStatus != liveStatus || previousDriverId != liveDriver) &&
          (fetchedOngoingOrder == null ||
           (previousOrder.id == fetchedOngoingOrder.id &&
            ((liveDriver != previousDriverId && fetchedDriver != liveDriver) ||
             (liveDriver == fetchedDriver &&
              _statusProgressRank(fetchedOngoingOrder.status) < _statusProgressRank(liveStatus)))))) {
        bookingProbe((p) => p.emit(TracePoint.lateResult, order: fetchedOngoingOrder, flag: true));
        requireBookingVerification();
        return;
      }
      if (fetchedOngoingOrder != null && previousOrder?.id == fetchedOngoingOrder.id &&
          liveDriver == fetchedDriver && _verification.holdRegression(
            bookingId: fetchedOngoingOrder.id, driverId: liveDriver,
            currentRank: _statusProgressRank(liveStatus),
            receivedRank: _statusProgressRank(fetchedOngoingOrder.status))) {
        requireBookingVerification();
        return;
      }
      if (fetchedOngoingOrder != null && !_isMeaningfulOrderStatus(fetchedOngoingOrder.status)) {
        requireBookingVerification();
        return;
      }
      _verification.reset();
      BookingDiagnostics.instance.log(
        BookingEvent.apiResponse,
        order: fetchedOngoingOrder,
        id: fetchedOngoingOrder == null ? beforeRefresh?.id : null,
        request: trace,
        actor: actor,
        reason: fetchedOngoingOrder == null ? BookingReason.emptyResponse : null,
      );
      if (fetchedOngoingOrder == null) {
        if (hadExistingOngoingOrder &&
            previousOrderCode.isNotEmpty &&
            _normalizeOrderStatus(_latestFirestoreStatus) == "cancelled") {
          ongoingOrder?.status = "cancelled";
          await _handleCancelledOrderState(ongoingOrder);
          return;
        }
        final shouldRestoreCompletedReceipt = hadExistingOngoingOrder &&
            _shouldAttemptCompletedReceiptRestoreFromFetchedNull(
              previousOrderStatus,
            );
        if (shouldRestoreCompletedReceipt) {
          final restored =
              await _restoreCompletedReceiptOrderForCurrentBooking();
          if (superseded(restored ? ongoingOrder : previousOrder)) return;
          if (restored) {
            await loadUIByOngoingOrderStatus(forceStop: forceStop);
            return;
          }
        }
        BookingDiagnostics.instance.log(
          BookingEvent.bookingRemoved,
          order: ongoingOrder ?? beforeRefresh,
          actor: actor,
          request: trace,
          reason: BookingReason.emptyResponse,
        );
        ongoingOrder = null;
        await loadUIByOngoingOrderStatus();
        return;
      }
      final fetchedBackendStatus =
          _normalizeOrderStatus(fetchedOngoingOrder.status);
      final isSubmittedBooking =
          _submittedBookingFare?.orderId == fetchedOngoingOrder.id;
      final hasConfirmedSubmittedFare = isSubmittedBooking &&
          (fetchedOngoingOrder.driverId != null ||
              fetchedOngoingOrder.driver != null ||
              !_isPendingWithoutDriverFareOverrideStatus(fetchedBackendStatus));
      if (hasConfirmedSubmittedFare ||
          (_submittedBookingFare != null && !isSubmittedBooking)) {
        _submittedBookingFare = null;
      }
      BookingDiagnostics.instance.log(
        BookingEvent.bookingReceived,
        order: fetchedOngoingOrder,
        request: trace,
        actor: actor,
        signal: _latestFirestoreStatus,
      );
      ongoingOrder = fetchedOngoingOrder;
      if (_submittedErrandsNote case final submitted?) {
        if (submitted.orderId != fetchedOngoingOrder.id) {
          _submittedErrandsNote = null;
        } else if (!disposed && errandsNoteController.text.trim() == submitted.note) {
          errandsNoteController.clear();
        }
      }
      _pendingBookingFareOverride = null;
      _applyPendingDriverDistantFareToOngoingOrder();
      _reconcilePendingOngoingOrderFareOverride();
      ongoingOrder?.status = _normalizeOrderStatus(ongoingOrder?.status);
      if (hasConfirmedSubmittedFare) {
        _pendingStatusFareVisualOverride = null;
      } else if (_isPendingWithoutDriverFareOverrideStatus(ongoingOrder?.status) &&
          ((pendingStatusFareVisualOverride != null &&
                  pendingStatusFareVisualOverride > 0) ||
              (pendingBookingFareOverride != null &&
                  pendingBookingFareOverride > 0))) {
        _pendingStatusFareVisualOverride =
            pendingStatusFareVisualOverride ?? pendingBookingFareOverride!;
      } else if (!_isPendingWithoutDriverFareOverrideStatus(
          ongoingOrder?.status)) {
        _pendingStatusFareVisualOverride = null;
      }
      _reconcilePendingStatusFareVisualOverride();
      final nextOrderCode = ongoingOrder?.code?.trim() ?? "";
      final isSameOngoingOrder =
          nextOrderCode.isNotEmpty && nextOrderCode == previousOrderCode;
      final shouldKeepFresherFirestoreStatus =
          isSameOngoingOrder && previousDriverId == fetchedDriver &&
          _shouldKeepFresherFirestoreStatusOverFetchedBackend(
        fetchedBackendStatus: fetchedBackendStatus,
        refresh: refresh,
        signalReason: signalReason,
      );
      if (shouldKeepFresherFirestoreStatus) {
        ongoingOrder?.status = _normalizeOrderStatus(_latestFirestoreStatus);
      } else if (_isMeaningfulOrderStatus(fetchedBackendStatus) &&
          fetchedBackendStatus != "cancelled" &&
          fetchedBackendStatus != "failed") {
        ongoingOrder?.status = fetchedBackendStatus;
        _latestFirestoreStatus = fetchedBackendStatus;
      }
      ongoingOrder?.status = _normalizeOrderStatus(ongoingOrder?.status);
      final nextOrderStatus = _normalizeOrderStatus(ongoingOrder?.status);
      final nextDriverId = ongoingOrder?.driverId ?? ongoingOrder?.driver?.id;
      _sendAssignedErrandsNote(nextDriverId);
      _resetTerminalDialogKeyForActiveNonTerminalOrder();
      hasHydratedOngoingOrderMeta = isSameOngoingOrder &&
              previousHydratedOrderMeta &&
              nextOrderStatus.isNotEmpty &&
              nextOrderStatus != "null"
          ? true
          : false;
      final cachedFirestoreUserSeen = _latestFirestoreUserSeen;
      final cachedFirestoreDriverMessage = _latestFirestoreDriverMessage;
      userSeen = isSameOngoingOrder
          ? previousUserSeen
          : (cachedFirestoreUserSeen ?? true);
      dvrMessage = isSameOngoingOrder
          ? previousDriverMessage
          : cachedFirestoreDriverMessage;
      final latestFirestoreCancelRequestStatus =
          (_latestFirestoreCancelRequestStatus ?? "").trim();
      cancelRequestStatus = latestFirestoreCancelRequestStatus.isNotEmpty &&
              latestFirestoreCancelRequestStatus.toLowerCase() != "null"
          ? latestFirestoreCancelRequestStatus
          : (isSameOngoingOrder ? previousCancelRequestStatus : "");
      notifyListeners();
      if (ongoingOrder != null) {
        final hasDriverChanged = previousDriverId != nextDriverId &&
            "${nextDriverId ?? ""}".trim().isNotEmpty &&
            "${nextDriverId ?? ""}".trim().toLowerCase() != "null";
        if (hasDriverChanged &&
            _isMeaningfulOrderStatus(fetchedBackendStatus) &&
            !shouldKeepFresherFirestoreStatus) {
          ongoingOrder?.status = fetchedBackendStatus;
          if (_isMeaningfulOrderStatus(_latestFirestoreStatus)) {
            _latestFirestoreStatus = fetchedBackendStatus;
          }
        }
        final shouldResetPendingRedraw =
            (nextOrderStatus == "pending" || nextOrderStatus == "preparing") &&
                (!isSameOngoingOrder ||
                    previousOrderStatus != nextOrderStatus ||
                    previousDriverId != nextDriverId);
        if (shouldResetPendingRedraw) {
          lastStatus = null;
          notifyListeners();
        }
        await startHandlingOngoingOrder(forceStop: forceStop);
        if (superseded(fetchedOngoingOrder)) return;
        if (hasDriverChanged) {
          await _resetAndRedrawMapForDriverChange(forceStop: forceStop);
        } else {
          await loadUIByOngoingOrderStatus(forceStop: forceStop);
        }
        bookingId = ongoingOrder?.id ?? 0;
        notifyListeners();
      }
    } catch (error) {
      BookingDiagnostics.instance.log(
        BookingEvent.refreshFailed,
        order: ongoingOrder ?? beforeRefresh,
        request: trace,
        actor: actor,
        error: error,
      );
      if (superseded(previousOrder)) return;
      if (chatHint != null && !hadExistingOngoingOrder) return;
      if (actor != null || hadExistingOngoingOrder) requireBookingVerification();
      if (hadExistingOngoingOrder) {
        bookingProbe((p) => p.emit(TracePoint.statusResolved, order: previousOrder,
            flag: true, request: trace, critical: true));
      } else {
        BookingDiagnostics.instance.log(
          BookingEvent.bookingRemoved,
          order: ongoingOrder ?? beforeRefresh,
          actor: actor,
          request: trace,
          reason: BookingReason.refreshError,
        );
        ongoingOrder = null;
        await loadUIByOngoingOrderStatus();
      }
      return;
    } finally {
      if (chatHint == null) setBusyForObject(previousOrder, false);
    }
    notifyListeners();
    if (ongoingOrder == null) {
      if (showSnack) {
        if (!snackShown) {
          ScaffoldMessenger.of(Get.context!).clearSnackBars();
          ScaffoldMessenger.of(
            Get.context!,
          ).showSnackBar(
            const SnackBar(
              backgroundColor: Colors.red,
              content: Text(
                "No driver found. Try again later",
                style: TextStyle(
                  color: Colors.white,
                ),
              ),
            ),
          );
          snackShown = true;
        }
      }
    }
    notifyListeners();
  }

  String? _bookingPaymentError(double fare, int? expectedId) {
    if (isBool(AuthService.currentUser?.isProvider)) return null;
    if (paymentId == 8 || expectedId == 8) {
      final balance = gLoad?.balance;
      if (balance == null || !balance.isFinite) {
        return "Unable to verify your TODA Load balance. Please refresh.";
      }
      if (balance < fare) {
        return "Insufficient TODA Load. Please buy load or select Cash.";
      }
    }
    if (expectedId != null && expectedId != paymentId) {
      return "Your payment method changed. Please review it and book again.";
    }
    return null;
  }

  bool _validateBookingPayment({double? fare, int? expectedId}) {
    final error = _bookingPaymentError(fare ?? displayedPreBookingFare, expectedId);
    if (error == null) return true;
    showError(error);
    return false;
  }

  processNewOrder() async {
    if (bookingActionsPaused) return;
    bookingProbe((p) => p.emit(TracePoint.bookTapped, order: ongoingOrder));
    if (!_validateErrandsNote() || !_promoReadyForBooking()) return;
    if (isErrandsBooking && _pendingBookingFareOverride != null) {
      _pendingBookingFareOverride = null;
      calculateTotalAmount();
    }
    if (pickupAddress == null) {
      ScaffoldMessenger.of(
        Get.context!,
      ).clearSnackBars();
      ScaffoldMessenger.of(
        Get.context!,
      ).showSnackBar(
        const SnackBar(
          backgroundColor: Colors.red,
          content: Text(
            "Please set your pickup address",
            style: TextStyle(
              color: Colors.white,
            ),
          ),
        ),
      );
    } else if (dropoffAddress == null) {
      ScaffoldMessenger.of(Get.context!).clearSnackBars();
      ScaffoldMessenger.of(
        Get.context!,
      ).showSnackBar(
        const SnackBar(
          backgroundColor: Colors.red,
          content: Text(
            "Please set your dropoff address",
            style: TextStyle(
              color: Colors.white,
            ),
          ),
        ),
      );
    } else if ((pickupAddress?.latLng == dropoffAddress?.latLng ||
            travelTime(selectedVehicle?.kmDistance ?? 0) == "0 secs") &&
        !AuthService.inReviewMode()) {
      ScaffoldMessenger.of(Get.context!).clearSnackBars();
      ScaffoldMessenger.of(
        Get.context!,
      ).showSnackBar(
        SnackBar(
          backgroundColor: Colors.red,
          content: Text(
            locUnavailable
                ? "Please try another location"
                : "Pickup and dropoff must differ",
            style: const TextStyle(
              color: Colors.white,
            ),
          ),
        ),
      );
    } else if (selectedVehicle == null) {
      ScaffoldMessenger.of(Get.context!).clearSnackBars();
      ScaffoldMessenger.of(
        Get.context!,
      ).showSnackBar(
        SnackBar(
          backgroundColor: Colors.red,
          content: Text(
            locUnavailable
                ? "Please try another location"
                : "Please select a vehicle",
            style: const TextStyle(
              color: Colors.white,
            ),
          ),
        ),
      );
    } else {
      if (!_validateBookingPayment()) return;
      if (AuthService.inReviewMode()) {
        showDialog(
          context: Get.context!,
          barrierDismissible: false,
          barrierColor: Colors.black.withValues(alpha: 0.5),
          useSafeArea: false,
          builder: (BuildContext context) {
            return PopScope(
              canPop: false,
              onPopInvokedWithResult: (
                didPop,
                result,
              ) async {
                if (didPop) {
                  return;
                }
              },
              child: AlertDialog(
                shape: const RoundedRectangleBorder(
                  borderRadius: BorderRadius.all(
                    Radius.circular(12),
                  ),
                ),
                icon: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Text(
                      "Searching for drivers",
                      style: TextStyle(
                        height: 1.05,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(
                      height: 18,
                    ),
                    LinearProgressIndicator(
                      backgroundColor: Colors.grey.shade400,
                      color: const Color(0xFF007BFF),
                    ),
                    const SizedBox(
                      height: 15,
                    ),
                    const Text(
                      "PPC TODA is searching for drivers near you. If this takes too long, there might be no available tricycle drivers near your current area.",
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(
                      height: 18,
                    ),
                    SizedBox(
                      height: 38,
                      child: ActionButton(
                        onTap: () {
                          cancelOrder();
                        },
                        height: 38,
                        text: "Cancel",
                        mainColor: Colors.red.shade100,
                        style: const TextStyle(
                          height: 1,
                          fontSize: 14,
                          color: Colors.red,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      } else {
        final searchTrip = _trip;
        final searchPromo = _promoGeneration;
        final searchRoute = _routeGeneration;
        final searchPaymentId = paymentId;
        AlertService().showLoading();
        try {
          snackShown = false;
          availableDriver = null;
          final vehicleTypeId = _driverSearchVehicleTypeId;
          if (vehicleTypeId == null) {
            throw "Vehicle type is unavailable for this booking";
          }
          availableDriver = await taxiRequest.findAvailableDriver(
            types: vehicleTypes,
            pickup: pickupAddress,
            dropoff: dropoffAddress,
            vehicleTypeId: vehicleTypeId,
          );
        } catch (e) {
          availableDriver = null;
        }
        AlertService().stopLoading(forceStop: true);
        if (disposed || searchTrip != _trip || searchPromo != _promoGeneration ||
            searchRoute != _routeGeneration) {
          return;
        }
        if (!_validateBookingPayment(expectedId: searchPaymentId)) return;
        if (availableDriver?.driver != null &&
            availableDriver!.kmDistance != 0) {
          if ((availableDriver?.pickupKm ?? 0.0) <=
              _driverSearchPickupKmLimit) {
            placeNewOrder();
          } else {
            _showDriverDistantDialog();
          }
        } else {
          if (!snackShown) {
            ScaffoldMessenger.of(Get.context!).clearSnackBars();
            ScaffoldMessenger.of(
              Get.context!,
            ).showSnackBar(
              const SnackBar(
                backgroundColor: Colors.red,
                content: Text(
                  "No driver found. Try again later",
                  style: TextStyle(
                    color: Colors.white,
                  ),
                ),
              ),
            );
            snackShown = true;
          }
        }
      }
    }
  }

  placeNewOrder({
    bool manageLoading = true,
  }) async {
    if (bookingActionsPaused || _submittingBookingFare != null || !_validateErrandsNote() ||
        !_promoReadyForBooking() || !_validateBookingPayment()) {
      return;
    }
    final isErrands = isErrandsBooking;
    final errandsNote = errandsNoteController.text.trim();
    final isPartnerBooking = isBool(AuthService.currentUser?.isProvider);
    final quotedPartnerFee = selectedVehicle?.partnerFee;
    final partnerPaymentId = providerPaymentId;
    if (isPartnerBooking && partnerPaymentId == null) {
      unawaited(_refreshBackendPartnerMarkup());
      showError("Could not load your partner payment method. Refresh and try again.");
      return;
    }
    if (isPartnerBooking && quotedPartnerFee == null) {
      showError("Refresh the fare to load your partner fee before booking.");
      return;
    }

    // Keep the luggage fee in the preview only. The server adds it to the order.
    final resolvedBookingPayableFare = _resolvedBookingPayableFare;
    _submittingBookingFare =
        isErrands ? displayedPreBookingFare : resolvedBookingPayableFare;
    notifyListeners();
    final params = isPartnerBooking
        ? {
            "tip": 0.0,
            "total": resolvedBookingPayableFare,
            "is_pautos": false,
            "is_delivery": false,
            "has_luggage": isErrands,
            "quantity": isErrands ? 1 : 0,
            if (isErrands) "note": errandsNote,
            "discount": discount,
            "sub_total": subTotal,
            "payment_method": null,
            "payment_method_id": partnerPaymentId,
            "is_mov_reached": false,
            "quoted_partner_fee": quotedPartnerFee,
            "partner_booking_type": providerRiderTypeId == 8 ? "staff" : "guest",
            if (selectedVehicle?.partnerMarkupAmount != null)
              "quoted_partner_markup_amount":
                  providerRiderTypeId == 8 ? 0.0 : providerMarkupAmount,
            "markup_amount":
                providerRiderTypeId == 8 ? 0.0 : providerMarkupAmount,
            "vehicle_type_id": selectedVehicle?.id,
            "vehicle_type": selectedVehicle?.encrypted,
            "coupon_code": providerRiderTypeId == 8
                ? providerStaffCoupon?.code
                : null,
            "actual": {
              "lat": initLatLng?.lat,
              "lng": initLatLng?.lng,
            },
            "pickup": {
              "lat": pickupAddress?.coordinates.latitude,
              "lng": pickupAddress?.coordinates.longitude,
              "address": pickupAddress?.addressLine,
            },
            "dropoff": {
              "lat": dropoffAddress?.coordinates.latitude,
              "lng": dropoffAddress?.coordinates.longitude,
              "address": dropoffAddress?.addressLine,
            },
          }
        : {
            "is_pautos": false,
            "is_delivery": false,
            "has_luggage": isErrands,
            "quantity": isErrands ? 1 : 0,
            if (isErrands) "note": errandsNote,
            "is_mov_reached": false,
            "includes_ride_cover": false,
            "includes_shower_cap": false,
            "tip": 0.0,
            "discount": discount,
            "coupon_code": appliedCoupon?.code,
            "payment_method": null,
            "payment_method_id": paymentId,
            "total": resolvedBookingPayableFare,
            "sub_total": subTotal,
            "vehicle_type_id": selectedVehicle?.id,
            "vehicle_type": selectedVehicle?.encrypted,
            "actual": {
              "lat": initLatLng?.lat,
              "lng": initLatLng?.lng,
            },
            "pickup": {
              "lat": pickupAddress?.coordinates.latitude,
              "lng": pickupAddress?.coordinates.longitude,
              "address": pickupAddress?.addressLine,
            },
            "dropoff": {
              "lat": dropoffAddress?.coordinates.latitude,
              "lng": dropoffAddress?.coordinates.longitude,
              "address": dropoffAddress?.addressLine,
            },
          };
    if (!isErrands) {
      params["booking_service"] =
          bookingService == ServiceOption.eatOut ? "eat_out" : "express";
    }
    final submittedUserId = AuthService.currentUser?.id;
    final previousBookingId = ongoingOrder?.id;
    final submittedPromoGeneration = _promoGeneration;

    Future<bool> recoverPartnerBooking() async {
      if (!isPartnerBooking || disposed || submittedUserId == null ||
          AuthService.currentUser?.id != submittedUserId) {
        return false;
      }
      cHeaders = null;
      await getOngoingOrder(forceStop: true);
      final recovered = !disposed &&
          AuthService.currentUser?.id == submittedUserId &&
          ongoingOrder?.id != null &&
          ongoingOrder?.id != previousBookingId;
      if (recovered && isErrands) {
        _submittedErrandsNote = (orderId: ongoingOrder!.id!, note: errandsNote);
        errandsNoteController.clear();
      }
      return recovered;
    }

    if (manageLoading) {
      AlertService().showLoading();
    }
    try {
      ApiResponse apiResponse = await taxiRequest.placeNewOrderRequest(
        params: params,
      );
      if (manageLoading) {
        AlertService().stopLoading(forceStop: true);
      }
      if (apiResponse.allGood) {
        final body = apiResponse.body;
        final orderData = body is Map ? body["order"] : null;
        final orderId = orderData is Map ? parseInt(orderData["id"], "id") : null;
        bookingProbe((p) => p.emit(TracePoint.submittedOrder, id: orderId));
        if (isErrands && orderId != null) {
          _submittedErrandsNote = (orderId: orderId, note: errandsNote);
        }
        if (!isErrands && orderId != null && resolvedBookingPayableFare > 0) {
          _submittedBookingFare = (
            orderId: orderId,
            amount: resolvedBookingPayableFare,
          );
        }
        cHeaders = null;
        notifyListeners();
        await getOngoingOrder(forceStop: true);
      } else {
        final body = apiResponse.body;
        if (!disposed &&
            submittedPromoGeneration == _promoGeneration &&
            params['coupon_code'] != null &&
            body is Map &&
            body['error_code']?.toString().startsWith('coupon_') == true) {
          _submittingBookingFare = null;
          clearAppliedPromo();
        }
        final message = apiResponse.message.toLowerCase();
        if (message.contains("ongoing booking") && await recoverPartnerBooking()) {
          return;
        }
        notifyListeners();
        showError(formatLoadText(apiResponse.message));
      }
    } catch (e) {
      if (manageLoading) {
        AlertService().stopLoading(forceStop: true);
      }
      if (await recoverPartnerBooking()) return;
      notifyListeners();
      showError(e);
    } finally {
      _submittingBookingFare = null;
      if (!disposed) notifyListeners();
    }
  }

  cancelOrder() {
    if (bookingActionsPaused || ongoingOrder == null) return;
    int remainingRebookSeconds() {
      return _remainingRebookSecondsForOrder(ongoingOrder);
    }

    final initialRemainingRebookSeconds = remainingRebookSeconds();
    final initialRemainingCancelSeconds =
        _remainingCancelSecondsForOrder(ongoingOrder);
    final canShowGetNewDriverNowButtonForCurrentOrder =
        canShowGetNewDriverNowAction(
      status: ongoingOrder?.status,
      driver: ongoingOrder?.driver,
      driverId: ongoingOrder?.driverId,
    );
    final canShowRequestCancellationButtonForCurrentOrder =
        canShowRequestCancellationPill(
      status: ongoingOrder?.status,
      driver: ongoingOrder?.driver,
      driverId: ongoingOrder?.driverId,
    );
    final shouldShowRequestCancellationButton = !canCancelWithAcceptedRequest &&
        canShowRequestCancellationButtonForCurrentOrder &&
        initialRemainingCancelSeconds > 0 &&
        initialRemainingRebookSeconds == 0 &&
        canRebookAfterWaitWithoutDriverChat &&
        !hasAcceptedCancelRequest;
    final showBookingCancellationPills = !AuthService.inReviewMode();

    Widget bookingCancellationBottomContent() {
      Widget buildPill({
        required String label,
        required Color color,
        required Future<void> Function() onTap,
      }) {
        return SizedBox(
          width: double.infinity,
          height: 38,
          child: WidgetButton(
            onTap: () async => onTap(),
            mainColor: color.withValues(alpha: 0.08),
            interactionColor: color.withValues(alpha: 0.18),
            useDefaultHoverColor: false,
            borderRadius: 1000,
            child: Container(
              decoration: BoxDecoration(
                borderRadius: const BorderRadius.all(
                  Radius.circular(1000),
                ),
                border: Border.all(
                  color: color.withValues(alpha: 0.18),
                ),
              ),
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Text(
                    label,
                    style: TextStyle(
                      height: 1,
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      color: color,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      }

      final supportLink = Center(
        child: WidgetButton(
          onTap: () async {
            Get.back();
            await showFacebookSupportDialog(Get.context!);
          },
          borderRadius: 6,
          mainColor: Colors.transparent,
          isTransparentColor: true,
          useDefaultHoverColor: false,
          suppressInteraction: true,
          child: RichText(
            textAlign: TextAlign.center,
            text: const TextSpan(
              children: [
                TextSpan(
                  text: "Need help? ",
                  style: TextStyle(
                    height: 1.15,
                    fontSize: 14,
                    fontWeight: FontWeight.w400,
                    color: Color(0xFF030744),
                  ),
                ),
                TextSpan(
                  text: "Contact",
                  style: TextStyle(
                    height: 1.15,
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF007BFF),
                  ),
                ),
                TextSpan(
                  text: " or ",
                  style: TextStyle(
                    height: 1.15,
                    fontSize: 14,
                    fontWeight: FontWeight.w400,
                    color: Color(0xFF030744),
                  ),
                ),
                TextSpan(
                  text: "Message",
                  style: TextStyle(
                    height: 1.15,
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF007BFF),
                  ),
                ),
                TextSpan(
                  text: " us!",
                  style: TextStyle(
                    height: 1.15,
                    fontSize: 14,
                    fontWeight: FontWeight.w400,
                    color: Color(0xFF030744),
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showBookingCancellationPills) ...[
            if (canShowGetNewDriverNowButtonForCurrentOrder)
              buildPill(
                label: "Get a new driver now!",
                color: const Color(0xFF007BFF),
                onTap: () async {
                  await processAcceptedCancelRequestRebook();
                },
              ),
            if (shouldShowRequestCancellationButton) ...[
              SizedBox(
                height: canShowGetNewDriverNowButtonForCurrentOrder
                    ? AlertService.actionGap
                    : 0,
              ),
              buildPill(
                label: "Request cancellation",
                color: Colors.red,
                onTap: () async {
                  Get.back();
                  await sendQuickChatMessage(
                    "Request cancellation",
                    isRequestCancellation: true,
                    openChatAfter: true,
                  );
                },
              ),
            ],
            const SizedBox(height: AlertService.actionGap),
          ],
          supportLink,
        ],
      );
    }

    if (!canOpenCancelFlow) {
      final message = hasDriverChatMessage
          ? "Cancellation is unavailable once the driver has already sent a chat."
          : "Please wait for $initialRemainingRebookSeconds second${initialRemainingRebookSeconds == 1 ? "" : "s"} or get a new driver now!";
      ScaffoldMessenger.of(Get.context!).clearSnackBars();
      ScaffoldMessenger.of(Get.context!).showSnackBar(
        SnackBar(
          backgroundColor: Colors.red,
          content: Text(
            message,
            style: const TextStyle(
              color: Colors.white,
            ),
          ),
        ),
      );
      return;
    }
    AlertService().showAppAlert(
      asset: AppLotties.confirm,
      title: "Booking Cancellation",
      content: "Do you want to cancel this booking?",
      hideThird: true,
      hideCancel: false,
      cancelText: "No",
      confirmText: "Yes",
      confirmColor: Colors.red,
      bottomWidget: bookingCancellationBottomContent(),
      cancelAction: () async {
        Get.back();
      },
      confirmAction: () async {
        Get.back();
        await processAcceptedCancelRequestCancel();
      },
    );
  }

  void _showCancelFlowWaitSnackBar(
    int seconds, {
    bool includeRequestCancellation = false,
  }) {
    final message = includeRequestCancellation
        ? "Please wait for $seconds second${seconds == 1 ? "" : "s"}. Request cancellation or get a new driver now!"
        : "Please wait for $seconds second${seconds == 1 ? "" : "s"} or get a new driver now!";
    ScaffoldMessenger.of(Get.context!).clearSnackBars();
    ScaffoldMessenger.of(Get.context!).showSnackBar(
      SnackBar(
        backgroundColor: Colors.red,
        content: Text(
          message,
          style: const TextStyle(
            color: Colors.white,
          ),
        ),
      ),
    );
  }

  Future<void> processAcceptedCancelRequestRebook() async {
    if (bookingActionsPaused || ongoingOrder == null) return;
    bookingProbe((p) => p.emit(TracePoint.rebookSearch, order: ongoingOrder));
    final latestRemainingRebookSeconds =
        _remainingRebookSecondsForOrder(ongoingOrder);
    if (!canCancelWithAcceptedRequest && latestRemainingRebookSeconds > 0) {
      _showCancelFlowWaitSnackBar(latestRemainingRebookSeconds);
      return;
    }

    Get.until((route) => route.isFirst);
    try {
      AlertService().showLoading();
      final originalId = ongoingOrder?.id;
      await _findAvailableDriverForRebook();
      AlertService().stopLoading(forceStop: true);
      if (bookingActionsPaused || ongoingOrder?.id != originalId) return;
      if (availableDriver?.driver != null && availableDriver!.kmDistance != 0) {
        if ((availableDriver?.pickupKm ?? 0.0) <= _driverSearchPickupKmLimit) {
          await _placeRebookOrder();
        } else {
          await _showDriverDistantDialog(
            onAccept: () {
              _placeRebookOrder();
            },
          );
        }
      } else {
        if (!snackShown) {
          ScaffoldMessenger.of(Get.context!).clearSnackBars();
          ScaffoldMessenger.of(
            Get.context!,
          ).showSnackBar(
            const SnackBar(
              backgroundColor: Colors.red,
              content: Text(
                "No driver found. Try again later",
                style: TextStyle(
                  color: Colors.white,
                ),
              ),
            ),
          );
          snackShown = true;
        }
      }
    } catch (e) {
      showError(e);
    }
  }

  Future<void> processAcceptedCancelRequestCancel() async {
    if (bookingActionsPaused || ongoingOrder == null) return;
    final latestRemainingCancelSeconds =
        _remainingCancelSecondsForOrder(ongoingOrder);
    if (!canCancelWithAcceptedRequest && latestRemainingCancelSeconds > 0) {
      _showCancelFlowWaitSnackBar(
        latestRemainingCancelSeconds,
        includeRequestCancellation:
            canRebookAfterWaitWithoutDriverChat && !hasAcceptedCancelRequest,
      );
      return;
    }

    if (AuthService.inReviewMode()) {
      Get.back();
      return;
    }

    AlertService().showLoading();
    try {
      final orderCode = ongoingOrder?.code?.trim();
      ApiResponse apiResponse = await taxiRequest.cancelOrderRequest(
        id: ongoingOrder!.id!,
        reason: "initiated by passenger",
        rebook: false,
      );
      if (disposed || ongoingOrder?.code?.trim() != orderCode) {
        AlertService().stopLoading(forceStop: true);
        return;
      }
      if (apiResponse.allGood) {
        AlertService().stopLoading(forceStop: true);
        if (orderCode != null && orderCode.isNotEmpty) {
          await markCurrentOrderUserSeen();
        } else {
          _acknowledgeHomeChatPreviewLocally();
          notifyListeners();
        }
      } else {
        throw apiResponse.message;
      }
    } catch (e) {
      requireBookingVerification();
      if (!isChatViewOpen) {
        Get.until((route) => route.isFirst);
      }
      showError(e);
    }
  }

  void confirmAcceptedCancelRequestCancel() {
    if (bookingActionsPaused || ongoingOrder == null) return;
    AlertService().showAppAlert(
      asset: AppLotties.confirm,
      title: "Are you sure?",
      content: "Do you want to cancel this booking?",
      hideCancel: false,
      cancelText: "No",
      confirmText: "Yes",
      confirmColor: Colors.red,
      cancelAction: () async {
        Get.back();
      },
      confirmAction: () async {
        Get.back();
        await processAcceptedCancelRequestCancel();
      },
    );
  }

  void confirmAcceptedCancelRequestRebook() {
    if (bookingActionsPaused || ongoingOrder == null) return;
    AlertService().showAppAlert(
      asset: AppLotties.confirm,
      title: "Are you sure?",
      content: "Do you want to get a new driver now?",
      hideCancel: false,
      cancelText: "No",
      confirmText: "Yes",
      confirmColor: const Color(0xFF007BFF),
      cancelAction: () async {
        Get.back();
      },
      confirmAction: () async {
        Get.back();
        await processAcceptedCancelRequestRebook();
      },
    );
  }

  Future<void> _findAvailableDriverForRebook() async {
    snackShown = false;
    availableDriver = null;
    try {
      final vehicleTypeId = _driverSearchVehicleTypeId;
      if (vehicleTypeId == null) {
        throw "Vehicle type is unavailable for this booking";
      }
      availableDriver = await taxiRequest.findAvailableDriver(
        types: vehicleTypes,
        pickup: pickupAddress,
        dropoff: dropoffAddress,
        vehicleTypeId: vehicleTypeId,
      );
    } catch (e) {
      availableDriver = null;
    }
  }

  Future<void> _placeRebookOrder() async {
    if (bookingActionsPaused || ongoingOrder == null) return;
    notifyListeners();
    try {
      final originalId = ongoingOrder?.id;
      ApiResponse apiResponse = await taxiRequest.passOrderRequest(
        reason: "rebook",
        id: ongoingOrder!.id!,
        targetDriverId: availableDriver!.driver!.id!,
      );
      if (disposed || ongoingOrder?.id != originalId) {
        AlertService().stopLoading(forceStop: true);
        return;
      }
      if (!apiResponse.allGood) {
        throw apiResponse.message;
      }
      if (ongoingOrder != null && availableDriver?.driver != null) {
        ongoingOrder!.driver = availableDriver!.driver;
        ongoingOrder!.driverId = availableDriver!.driver!.id;
        _sendAssignedErrandsNote(ongoingOrder!.driverId);
        _latestSyncedDriverLatLng = ongoingOrder!.driverLatLng;
        driverPositionRotation = 0;
        notifyListeners();
      }
      final orderCode = ongoingOrder?.code?.trim();
      if (orderCode != null && orderCode.isNotEmpty) {
        await fbStore.collection("orders").doc(orderCode).update(
          {
            "driver_accept_id": null,
            "driver_accept_latitude": null,
            "driver_accept_longitude": null,
            "userSeen": true,
          },
        );
      }
      _acknowledgeHomeChatPreviewLocally();
      final chatEntity = _buildUserChatEntity();
      final currentUserName = (ongoingOrder?.user?.name ?? "User").trim();
      final newDriverName = (availableDriver?.driver?.name ?? "Driver").trim();
      if (chatEntity != null && newDriverName.isNotEmpty) {
        final message =
            "$currentUserName rebooked for a new driver and was assigned to $newDriverName!";
        final chatRef = fbStore.collection("${chatEntity.path}/Activity");
        final chatMessage = ChatMessage(
          text: message,
          user: chatEntity.mainUser!.toChatUser(),
          createdAt: DateTime.now().toUtc(),
        );

        await chatRef.doc().set(Chat.jsonFrom(chatMessage)).timeout(
              const Duration(seconds: 30),
            );
        chatEntity.onMessageSent(
          message,
          chatEntity,
        );
      }
      AlertService().stopLoading(forceStop: true);
    } catch (e) {
      requireBookingVerification();
      _pendingStatusFareVisualOverride = null;
      _pendingOngoingOrderFareOverride = null;
      notifyListeners();
      showError(e);
    }
  }

  int _remainingCancelSecondsForOrder(Order? order) {
    final createdAt = order?.createdAt ?? order?.taxiOrder?.createdAt;
    if (createdAt == null) {
      return 0;
    }

    final cancelAvailableAt = createdAt.toLocal().add(
          const Duration(minutes: 5),
        );
    final remaining = cancelAvailableAt.difference(DateTime.now()).inSeconds;
    return remaining > 0 ? remaining : 0;
  }

  int _remainingRebookSecondsForOrder(Order? order) {
    final createdAt = order?.createdAt ?? order?.taxiOrder?.createdAt;
    if (createdAt == null) {
      return 0;
    }

    final rebookAvailableAt = createdAt.toLocal().add(
          const Duration(minutes: 2),
        );
    final remaining = rebookAvailableAt.difference(DateTime.now()).inSeconds;
    return remaining > 0 ? remaining : 0;
  }

  stopAllListeners() {
    bookingProbe(
      (p) => p.emit(TracePoint.listenersStopped, order: ongoingOrder),
    );
    _cancelDelayedSignalRefreshTimer();
    _orderStreamVersion++;
    orderUpdateStream?.cancel();
    globalTimer?.cancel();
    globalTimer = null;
    _isRefreshingOngoingOrderFromSignal = false;
    _hasPendingSignalRefresh = false;
    _pendingSignalRefreshReason = null;
    _pendingSignalRefreshForceStop = false;
    _activeOrderStreamCode = null;
    _lastProcessedOrderSnapshotKey = null;
    _lastProcessedOrderSyncedAtKey = null;
    _latestFirestoreStatus = null;
    _latestFirestoreCancelRequestStatus = null;
    _latestFirestoreUserSeen = null;
    _latestFirestoreDriverMessage = null;
    _driverMessageRevision = null;
    _latchedUnreadHomePreviewKey = null;
    _acknowledgedHomePreviewKey = null;
    _lastDriverSyncOrderRefreshAt = null;
    hasHydratedOngoingOrderMeta = false;
    _pendingStatusFareVisualOverride = null;
    _pendingBookingFareOverride = null;
    _pendingOngoingOrderFareOverride = null;
    _submittedBookingFare = null;
    _submittedErrandsNote = null;
    _driverLocationSyncOrderCode = null;
    _isSyncingDriverLocation = false;
    _latestSyncedDriverLatLng = null;
  }

  closeOrder() async {
    resetRoutePromos();
    LoadViewModel().getLoadBalance();
    stopAllListeners();
    bookingId = 0;
    selectedVehicle = null;
    dropoffAddress = null;
    pickupAddress = null;
    BookingDiagnostics.instance.log(
      BookingEvent.bookingRemoved,
      order: ongoingOrder,
      reason: BookingReason.cleanup,
    );
    ongoingOrder = null;
    deliveredReceiptOrder = null;
    _isRefreshingOngoingOrderFromSignal = false;
    _hasPendingSignalRefresh = false;
    _pendingSignalRefreshReason = null;
    _pendingSignalRefreshForceStop = false;
    _lastProcessedOrderSyncedAtKey = null;
    lastCenter = null;
    lastStatus = null;
    cancelRequestStatus = "";
    dvrMessage = null;
    _latestFirestoreStatus = null;
    _latestFirestoreCancelRequestStatus = null;
    _latestFirestoreUserSeen = null;
    _latestFirestoreDriverMessage = null;
    _latchedUnreadHomePreviewKey = null;
    _acknowledgedHomePreviewKey = null;
    hasHydratedOngoingOrderMeta = false;
    _pendingStatusFareVisualOverride = null;
    _pendingBookingFareOverride = null;
    _pendingOngoingOrderFareOverride = null;
    cHeaders = null;
    vehicleTypes = [];
    getOngoingOrder();
    clearGMapDetails();
    clearPickupDisplayState();
    notifyListeners();
  }

  startHandlingOngoingOrder({bool forceStop = false}) async {
    bookingProbe(
      (p) => p.emit(TracePoint.listenerRequested, order: ongoingOrder),
    );
    final orderCode = ongoingOrder?.code?.trim() ?? "";
    if (orderCode.isEmpty) {
      return;
    }
    final shouldRebindActiveOrderStream = forceStop;
    final isSameActiveOrderStream = !shouldRebindActiveOrderStream &&
        _activeOrderStreamCode == orderCode &&
        orderUpdateStream != null;
    if (dbTimer != null && dbTimer!.isActive) {
      dbTimer?.cancel();
    }
    dbTimer = null;
    if (!isSameActiveOrderStream) {
      final version = ++_orderStreamVersion;
      final actor = AuthService.currentUser?.id;
      bool currentStream() =>
          !disposed && version == _orderStreamVersion &&
          actor == AuthService.currentUser?.id && _activeOrderStreamCode == orderCode &&
          ongoingOrder?.code?.trim() == orderCode;
      orderUpdateStream?.cancel();
      _lastProcessedOrderSnapshotKey = null;
      _activeOrderStreamCode = orderCode;
      orderUpdateStream =
          fbStore.collection("orders").doc(orderCode).snapshots().listen(
        (event) async {
          if (!currentStream()) return;
          order = event.data();
          final snapshotKey = [
            orderCode,
            "${event.data()?["syncedAt"] ?? ""}",
            "${event.data()?["status"] ?? ""}",
            "${event.data()?["driver_id"] ?? ""}",
            "${event.data()?["userSeen"] ?? ""}",
            "${event.data()?["driverMessage"] ?? ""}",
            "${event.data()?["driverMessageRevision"] ?? ""}",
            "${event.data()?["cancel_request_status"] ?? ""}",
            "${event.data()?["markup_amount"] ?? ""}",
            "${event.data()?["includes_ride_cover"] ?? ""}",
            "${event.data()?["includes_shower_cap"] ?? ""}",
          ].join("|");
          if (_lastProcessedOrderSnapshotKey == snapshotKey) {
            return;
          }
          _lastProcessedOrderSnapshotKey = snapshotKey;
          try {
            final previousUserSeen = userSeen;
            final previousDriverMessage = dvrMessage;
            final previousCancelRequestStatus = cancelRequestStatus;
            final previousOrderSyncedAt = StorageService.prefs?.getString(
                  "orderSyncedAt",
                ) ??
                "";
            final nextOrderSyncedAt = "${event.data()?["syncedAt"] ?? ""}";
            final nextStatus =
                _normalizeOrderStatus("${event.data()?["status"]}");
            final hasMeaningfulNextStatus =
                _isMeaningfulOrderStatus(nextStatus);
            final nextDriverId = "${event.data()?["driver_id"] ?? ""}".trim();
            BookingDiagnostics.instance.log(
              BookingEvent.firebaseSnapshot,
              order: ongoingOrder,
              code: orderCode,
              signal: nextStatus,
              assigned: int.tryParse(nextDriverId),
              cached: event.metadata.isFromCache,
              pendingWrites: event.metadata.hasPendingWrites,
            );
              bookingProbe((p) => p.snapshot(ongoingOrder, event.data()));
            final nextMarkupAmount =
                parseDouble(event.data()?["markup_amount"], "markup_amount");
            final nextIncludesRideCover = parseBool(
              event.data()?["includes_ride_cover"],
              "includes_ride_cover",
            );
            final nextIncludesShowerCap = parseBool(
              event.data()?["includes_shower_cap"],
              "includes_shower_cap",
            );
            final snapshotData = event.data();
            final hasUserSeenValue =
                snapshotData?.containsKey("userSeen") ?? false;
            final rawNextUserSeenValue = hasUserSeenValue
                ? isBool(snapshotData?["userSeen"])
                : (previousUserSeen ?? true);
            final rawNextDriverMessage = snapshotData?["driverMessage"];
            final nextDriverMessageValue = rawNextDriverMessage == null
                ? (previousDriverMessage ?? "")
                : "$rawNextDriverMessage";
            final nextCancelRequestStatusValue =
                "${event.data()?["cancel_request_status"] ?? ""}".trim();
            final hasIncomingCancelRequestResolution =
                _isCancelRequestResolutionStatus(
                        nextCancelRequestStatusValue) &&
                    _isCancelRequestResolutionMessage(nextDriverMessageValue) &&
                    (previousCancelRequestStatus !=
                            nextCancelRequestStatusValue ||
                        previousDriverMessage != nextDriverMessageValue);
            final shouldForceUnreadForIncomingCancelResolution =
                hasIncomingCancelRequestResolution &&
                    !isChatViewOpen &&
                    !rawNextUserSeenValue;
            var nextUserSeenValue = shouldForceUnreadForIncomingCancelResolution
                ? false
                : rawNextUserSeenValue;
            _driverMessageRevision = snapshotData?["driverMessageRevision"];
            final nextHomePreviewKey = _homePreviewKey(
              nextDriverMessageValue,
            );
            if (nextHomePreviewKey != null) {
              if (_acknowledgedHomePreviewKey == nextHomePreviewKey) {
                nextUserSeenValue = true;
              } else {
                if (!nextUserSeenValue) {
                  _latchedUnreadHomePreviewKey = nextHomePreviewKey;
                }
                if (_latchedUnreadHomePreviewKey == nextHomePreviewKey) {
                  // Once shown, keep this exact message visible until the
                  // user closes or opens it. Background order syncs can
                  // briefly publish a stale userSeen=true value.
                  nextUserSeenValue = false;
                }
              }
            }
            final currentDriverId =
                "${ongoingOrder?.driverId ?? ongoingOrder?.driver?.id ?? ""}"
                    .trim();
            final hasDriverAssignmentChange = nextDriverId.isNotEmpty &&
                nextDriverId.toLowerCase() != "null" &&
                nextDriverId != currentDriverId;
            final currentStatus = _normalizeOrderStatus(ongoingOrder?.status);
            final shouldIgnoreStatusRegression =
                _shouldIgnoreFirestoreStatusRegression(
              currentStatus: currentStatus,
              nextStatus: nextStatus,
              allowRegression: hasDriverAssignmentChange,
            );
            userSeen = nextUserSeenValue;
            dvrMessage = nextDriverMessageValue;
            _latestFirestoreUserSeen = nextUserSeenValue;
            _latestFirestoreDriverMessage =
                nextDriverMessageValue.trim().isEmpty ||
                        nextDriverMessageValue.trim().toLowerCase() == "null"
                    ? null
                    : nextDriverMessageValue;
            _latestFirestoreCancelRequestStatus =
                nextCancelRequestStatusValue.isEmpty ||
                        nextCancelRequestStatusValue.toLowerCase() == "null"
                    ? null
                    : nextCancelRequestStatusValue;
              if (previousCancelRequestStatus != nextCancelRequestStatusValue) {
                bookingProbe(
                  (p) => p.emit(
                    TracePoint.cancelChanged,
                    order: ongoingOrder,
                    signal: nextCancelRequestStatusValue,
                  ),
                );
              }
            cancelRequestStatus = nextCancelRequestStatusValue;
            if (previousUserSeen != userSeen ||
                previousDriverMessage != dvrMessage ||
                previousCancelRequestStatus != cancelRequestStatus) {
              notifyListeners();
            }
            final currentOrder = ongoingOrder;
            if (currentOrder != null && !currentOrder.usesBackendPartnerFare) {
              if (currentOrder.taxiOrder?.hasLegacyPartnerBookingSnapshot != true) {
                if (nextIncludesRideCover) currentOrder.includesRideCover = true;
                if (nextIncludesShowerCap) currentOrder.includesShowerCap = true;
              }
              if (currentOrder.needsLegacyFareMetadata &&
                  (nextMarkupAmount ?? 0) > 0) {
                currentOrder.markupAmount = nextMarkupAmount;
              }
            }
            if (hasMeaningfulNextStatus && !shouldIgnoreStatusRegression) {
              _latestFirestoreStatus = nextStatus;
            }
            if (hasDriverAssignmentChange || nextStatus == 'failed') {
              requireBookingVerification();
              await _refreshOngoingOrderFromSignal(
                reason: 'driver_assignment_change', forceStop: forceStop);
              return;
            }
            if (ongoingOrder?.code == orderCode) {
              _sendAssignedErrandsNote(int.tryParse(nextDriverId));
            }
            if (ongoingOrder != null &&
                !shouldIgnoreStatusRegression &&
                hasMeaningfulNextStatus &&
                nextStatus != "cancelled" &&
                nextStatus != "failed" &&
                !isCompletedReceiptStatus(nextStatus)) {
              ongoingOrder?.status = nextStatus;
              _resetTerminalDialogKeyForActiveNonTerminalOrder();
            }
            if (hasMeaningfulNextStatus &&
                nextStatus == "cancelled" &&
                ongoingOrder != null) {
              final shouldConfirmCancelledWithBackend =
                  currentStatus.isNotEmpty &&
                      currentStatus != "cancelled" &&
                      currentStatus != "failed" &&
                      !isCompletedReceiptStatus(currentStatus);
              if (shouldConfirmCancelledWithBackend) {
                requireBookingVerification();
                await _refreshOngoingOrderFromSignal(
                  reason: "firestore_cancelled_confirmation",
                  forceStop: forceStop,
                );
                return;
              }
              if (_isCancelledStatusMismatch(
                currentStatus: currentStatus,
                firestoreStatus: nextStatus,
              )) {
                notifyListeners();
                unawaited(
                  _refreshOngoingOrderFromSignal(
                    reason: "cancelled_status_mismatch",
                    forceStop: forceStop,
                  ),
                );
                return;
              }
              ongoingOrder?.status = "cancelled";
              final nextReason = "${event.data()?["reason"] ?? ""}".trim();
              if (nextReason.isNotEmpty && nextReason.toLowerCase() != "null") {
                ongoingOrder?.reason = nextReason;
              }
              final nextCancelledByWho =
                  "${event.data()?["cancelled_by_who"] ?? ""}".trim();
              if (nextCancelledByWho.isNotEmpty &&
                  nextCancelledByWho.toLowerCase() != "null") {
                ongoingOrder?.cancelledByWho = nextCancelledByWho;
              }
              StorageService.prefs?.setString(
                "orderSyncedAt",
                "${event.data()?["syncedAt"]}",
              );
              await _handleCancelledOrderState(ongoingOrder);
              return;
            }
            if (hasMeaningfulNextStatus &&
                !shouldIgnoreStatusRegression &&
                isCompletedReceiptStatus(nextStatus)) {
              _scheduleDelayedSignalRefresh(
                reason: "completed_status_detected",
                forceStop: forceStop,
              );
              await _refreshOngoingOrderFromSignal(
                reason: "completed_status_detected",
                forceStop: forceStop,
              );
              return;
            }
            final hasStatusChange = hasMeaningfulNextStatus &&
                !shouldIgnoreStatusRegression &&
                currentStatus != nextStatus;
            if (ongoingOrder != null && hasStatusChange) {
              ongoingOrder?.status = nextStatus;
              notifyListeners();
            }
            final hasSyncedAtChange = nextOrderSyncedAt.isNotEmpty &&
                nextOrderSyncedAt != previousOrderSyncedAt &&
                _lastProcessedOrderSyncedAtKey !=
                    "$orderCode|$nextOrderSyncedAt";
            if (hasSyncedAtChange) {
              // Checkpoint before refreshing. A forced refresh rebinds the
              // Firestore stream, whose initial snapshot contains the same
              // syncedAt value. Saving it after the refresh caused that same
              // snapshot to recursively trigger another backend request.
              _lastProcessedOrderSyncedAtKey = "$orderCode|$nextOrderSyncedAt";
              await StorageService.prefs?.setString(
                "orderSyncedAt",
                nextOrderSyncedAt,
              );
              if (!currentStream()) {
                return;
              }
            }
            if (!isCompletedReceiptStatus(nextStatus) &&
                hasStatusChange &&
                currentStatus == "pending" &&
                nextStatus != "pending") {
              _scheduleDelayedSignalRefresh(
                reason: "pending_status_changed",
                forceStop: forceStop,
              );
              await _refreshOngoingOrderFromSignal(
                reason: "pending_status_changed",
                forceStop: forceStop,
              );
              return;
            }
            if (!isCompletedReceiptStatus(nextStatus) &&
                hasStatusChange &&
                !hasDriverAssignmentChange) {
              _scheduleDelayedSignalRefresh(
                reason: "status_change_without_driver_change",
                forceStop: forceStop,
              );
              await _refreshOngoingOrderFromSignal(
                reason: "status_change_without_driver_change",
                forceStop: forceStop,
              );
              return;
            } else if (!isCompletedReceiptStatus(nextStatus) &&
                hasDriverAssignmentChange) {
              _scheduleDelayedSignalRefresh(
                reason: hasStatusChange
                    ? "status_change_with_driver_change"
                    : "driver_assignment_change",
                forceStop: forceStop,
              );
              await _refreshOngoingOrderFromSignal(
                reason: hasStatusChange
                    ? "status_change_with_driver_change"
                    : "driver_assignment_change",
                forceStop: forceStop,
              );
              return;
            } else if (!isCompletedReceiptStatus(nextStatus) &&
                (hasStatusChange || hasDriverAssignmentChange)) {
              _scheduleDelayedSignalRefresh(
                reason: "fallback_status_or_driver_change",
                forceStop: forceStop,
              );
              await _refreshOngoingOrderFromSignal(
                reason: "fallback_status_or_driver_change",
                forceStop: forceStop,
              );
              return;
            } else if (!isCompletedReceiptStatus(nextStatus) &&
                hasSyncedAtChange) {
              _scheduleDelayedSignalRefresh(
                reason: "synced_at_changed",
                forceStop: forceStop,
              );
              await _refreshOngoingOrderFromSignal(
                reason: "synced_at_changed",
                forceStop: forceStop,
              );
              return;
            }
            _reconcilePendingOngoingOrderFareOverride();
            final previousHydratedOrderMeta = hasHydratedOngoingOrderMeta;
            hasHydratedOngoingOrderMeta = true;
            if (previousUserSeen != userSeen ||
                previousDriverMessage != dvrMessage ||
                previousCancelRequestStatus != cancelRequestStatus ||
                previousHydratedOrderMeta != hasHydratedOngoingOrderMeta) {
              notifyListeners();
            }
            StorageService.prefs?.setString(
              "orderSyncedAt",
              nextOrderSyncedAt,
            );
            if (nextOrderSyncedAt.isNotEmpty) {
              _lastProcessedOrderSyncedAtKey = "$orderCode|$nextOrderSyncedAt";
            }
          } catch (_) {}
        },
      );
    }
    syncDriverLocation(forceStop: forceStop);
  }

  loadUIByOngoingOrderStatus({
    bool forceStop = false,
    bool forceRedraw = false,
  }) async {
    if (ongoingOrder != null) {
      final currentDriverId =
          "${ongoingOrder?.driverId ?? ongoingOrder?.driver?.id ?? ""}".trim();
      if (ongoingOrder?.driver == null &&
          currentDriverId.isNotEmpty &&
          currentDriverId.toLowerCase() != "null") {
        await _applyDriverAssignmentFromFirestore(currentDriverId);
      }
      if (ongoingOrder?.driver == null) {
        final polledOrderCode = ongoingOrder?.code?.trim() ?? "";
        pickupAddress = Address(
          addressLine: ongoingOrder?.taxiOrder?.pickupAddress,
          coordinates: Coordinates(
            ongoingOrder?.taxiOrder?.pickupLatitude ?? 0.0,
            ongoingOrder?.taxiOrder?.pickupLongitude ?? 0.0,
          ),
        );
        dropoffAddress = Address(
          addressLine: ongoingOrder?.taxiOrder?.dropoffAddress,
          coordinates: Coordinates(
            ongoingOrder?.taxiOrder?.dropoffLatitude ?? 0.0,
            ongoingOrder?.taxiOrder?.dropoffLongitude ?? 0.0,
          ),
        );
        syncPickupDisplayFromAddress();
        if (pickupAddress != null && dropoffAddress != null) {
          await drawDropPolyLines(
            "pickup-dropoff",
            pickupAddress!.latLng,
            dropoffAddress!.latLng,
            null,
            autoFitMap: true,
            autoFitAnimated: true,
          );
        }
        if (_isPollingOngoingOrderWithoutDriver) {
          return;
        }
        _isPollingOngoingOrderWithoutDriver = true;
        try {
          await Future.delayed(
            const Duration(seconds: 5),
          );
          final currentOrderCode = ongoingOrder?.code?.trim() ?? "";
          final currentDriverId =
              "${ongoingOrder?.driverId ?? ongoingOrder?.driver?.id ?? ""}"
                  .trim();
          final shouldSkipPolling = polledOrderCode.isEmpty ||
              currentOrderCode != polledOrderCode ||
              ongoingOrder?.driver != null ||
              (currentDriverId.isNotEmpty &&
                  currentDriverId.toLowerCase() != "null");
          if (shouldSkipPolling) {
            return;
          }
          await getOngoingOrder(
            showSnack: true,
            forceStop: forceStop,
          );
        } finally {
          _isPollingOngoingOrderWithoutDriver = false;
        }
      } else {
        _isPollingOngoingOrderWithoutDriver = false;
        pickupAddress = Address(
          addressLine: ongoingOrder?.taxiOrder?.pickupAddress,
          coordinates: Coordinates(
            ongoingOrder?.taxiOrder?.pickupLatitude ?? 0.0,
            ongoingOrder?.taxiOrder?.pickupLongitude ?? 0.0,
          ),
        );
        dropoffAddress = Address(
          addressLine: ongoingOrder?.taxiOrder?.dropoffAddress,
          coordinates: Coordinates(
            ongoingOrder?.taxiOrder?.dropoffLatitude ?? 0.0,
            ongoingOrder?.taxiOrder?.dropoffLongitude ?? 0.0,
          ),
        );
        syncPickupDisplayFromAddress();
        switch (ongoingOrder?.status) {
          case "pending":
            if (forceRedraw || lastStatus != ongoingOrder?.status) {
              lastStatus = ongoingOrder?.status;
              notifyListeners();
              if (_hasAssignedOngoingDriver &&
                  _assignedDriverLatLngOrNull != null) {
                await drawPickPolyLines(
                  "driver-pickup",
                  ongoingOrder!.taxiOrder!.pickupLatLng,
                  _assignedDriverLatLngOrNull!,
                );
              } else if (ongoingOrder?.taxiOrder?.dropoffLatLng != null) {
                await drawDropPolyLines(
                  "pickup-dropoff",
                  ongoingOrder!.taxiOrder!.pickupLatLng,
                  ongoingOrder!.taxiOrder!.dropoffLatLng,
                  null,
                );
              }
              _centerOngoingOrderForStatusChange();
            }
            break;
          case "preparing":
            if (forceRedraw || lastStatus != ongoingOrder?.status) {
              lastStatus = ongoingOrder?.status;
              notifyListeners();
              if (_hasAssignedOngoingDriver &&
                  _assignedDriverLatLngOrNull != null) {
                await drawPickPolyLines(
                  "driver-pickup",
                  ongoingOrder!.taxiOrder!.pickupLatLng,
                  _assignedDriverLatLngOrNull!,
                );
              } else if (ongoingOrder?.taxiOrder?.dropoffLatLng != null) {
                await drawDropPolyLines(
                  "pickup-dropoff",
                  ongoingOrder!.taxiOrder!.pickupLatLng,
                  ongoingOrder!.taxiOrder!.dropoffLatLng,
                  null,
                );
              }
              _centerOngoingOrderForStatusChange();
            }
          case "ready":
            if (forceRedraw || lastStatus != ongoingOrder?.status) {
              lastStatus = ongoingOrder?.status;
              notifyListeners();
              if (_hasAssignedOngoingDriver &&
                  _assignedDriverLatLngOrNull != null) {
                await drawPickPolyLines(
                  "driver-pickup",
                  ongoingOrder!.taxiOrder!.pickupLatLng,
                  _assignedDriverLatLngOrNull!,
                );
              } else if (ongoingOrder?.taxiOrder?.dropoffLatLng != null) {
                await drawDropPolyLines(
                  "pickup-dropoff",
                  ongoingOrder!.taxiOrder!.pickupLatLng,
                  ongoingOrder!.taxiOrder!.dropoffLatLng,
                  null,
                );
              }
              _centerOngoingOrderForStatusChange();
            }
            break;
          case "enroute":
            if (forceRedraw || lastStatus != ongoingOrder?.status) {
              lastStatus = ongoingOrder?.status;
              notifyListeners();
              await drawDropPolyLines(
                "pickup-dropoff",
                ongoingOrder?.taxiOrder?.pickupLatLng ?? pickupAddress!.latLng,
                ongoingOrder?.taxiOrder?.dropoffLatLng ??
                    dropoffAddress!.latLng,
                _assignedDriverLatLngOrNull,
              );
              _centerOngoingOrderForStatusChange();
            }
            break;
          case "delivered":
          case "completed":
          case "successful":
            cHeaders = null;
            notifyListeners();
            if (lastStatus != ongoingOrder?.status) {
              _cacheDeliveredReceiptOrderIfValid(ongoingOrder);
              final orderId = ongoingOrder?.id;
              if (orderId == null) return;
              final receipt = await _fetchCompletedReceipt(orderId);
              if (ongoingOrder?.id != orderId) return;
              if (receipt != null) {
                ongoingOrder = receipt;
                deliveredReceiptOrder = receipt;
              }
              lastStatus = ongoingOrder?.status;
              unawaited(_refreshBackendPartnerMarkup());
              notifyListeners();
              stopAllListeners();
            }
            break;
          case "failed":
            cHeaders = null;
            notifyListeners();
            BookingDiagnostics.instance.log(
              BookingEvent.bookingRemoved,
              order: ongoingOrder,
              reason: BookingReason.failed,
            );
            ongoingOrder = null;
            break;
          case "cancelled":
            await _handleCancelledOrderState(ongoingOrder);
            break;
          default:
            cHeaders = null;
            notifyListeners();
            BookingDiagnostics.instance.log(
              BookingEvent.bookingRemoved,
              order: ongoingOrder,
              reason: BookingReason.unknownStatus,
            );
            ongoingOrder = null;
            break;
        }
      }
    } else {
      final restoredCompletedReceipt = bookingId != 0 &&
          await _restoreCompletedReceiptOrderForCurrentBooking();
      if (restoredCompletedReceipt) {
        bookingProbe(
          (p) => p.emit(TracePoint.receiptRestored, order: ongoingOrder),
        );
        cHeaders = null;
        notifyListeners();
        stopAllListeners();
        return;
      }
      cHeaders = null;
      notifyListeners();
      ongoingOrder = null;
      if (bookingId != 0) {
        Order? lastOrder;
        try {
          lastOrder = await taxiRequest.lastOrderRequest();
        } catch (_) {
          lastOrder = null;
        }
        if (lastOrder?.id == bookingId && lastOrder?.status == "cancelled") {
          await _handleCancelledOrderState(lastOrder);
        }
      }
    }
  }

  syncDriverLocation({bool forceStop = false}) {
    final orderCode = ongoingOrder?.code?.trim();
    final driverId =
        "${ongoingOrder?.driverId ?? ongoingOrder?.driver?.id ?? ""}".trim();
    if (ongoingOrder == null ||
        !AuthService.isLoggedIn() ||
        orderCode == null ||
        orderCode.isEmpty ||
        (ongoingOrder?.driver == null &&
            (driverId.isEmpty || driverId.toLowerCase() == "null"))) {
      tempTimerDebug(
        "home.global_driver_sync",
        "cancel_ineligible",
        details: {
          "forceStop": forceStop,
          "orderCode": orderCode,
          "status": ongoingOrder?.status,
          "driverId": driverId,
          "isLoggedIn": AuthService.isLoggedIn(),
        },
      );
      globalTimer?.cancel();
      globalTimer = null;
      _driverLocationSyncOrderCode = null;
      _lastDriverSyncOrderRefreshAt = null;
      _isSyncingDriverLocation = false;
      return;
    }

    if (globalTimer != null &&
        globalTimer!.isActive &&
        _driverLocationSyncOrderCode == orderCode) {
      tempTimerDebug(
        "home.global_driver_sync",
        "skip_existing_active",
        details: {
          "forceStop": forceStop,
          "orderCode": orderCode,
        },
      );
      return;
    }

    final instanceId = nextTempTimerInstanceId("home.global_driver_sync");
    tempTimerDebug(
      "home.global_driver_sync",
      "schedule",
      details: {
        "instanceId": instanceId,
        "forceStop": forceStop,
        "orderCode": orderCode,
        "seconds":
            AppStrings.homeSettingsObject?["ongoing_trip_sync_seconds"] ?? 5,
      },
    );
    globalTimer?.cancel();
    _driverLocationSyncOrderCode = orderCode;

    Future<void> syncTick() async {
      tempTimerDebug(
        "home.global_driver_sync",
        "tick_start",
        details: {
          "instanceId": tempTimerInstanceId(globalTimer) ?? instanceId,
          "forceStop": forceStop,
          "orderCode": orderCode,
          "isSyncing": _isSyncingDriverLocation,
        },
      );
      if (_isSyncingDriverLocation) {
        tempTimerDebug(
          "home.global_driver_sync",
          "tick_skip_busy",
          details: {
            "orderCode": orderCode,
          },
        );
        return;
      }
      if (ongoingOrder == null || !AuthService.isLoggedIn()) {
        tempTimerDebug(
          "home.global_driver_sync",
          "tick_cancel_missing_order_or_auth",
          details: {
            "orderCode": orderCode,
            "hasOrder": ongoingOrder != null,
            "isLoggedIn": AuthService.isLoggedIn(),
          },
        );
        globalTimer?.cancel();
        globalTimer = null;
        _driverLocationSyncOrderCode = null;
        _lastDriverSyncOrderRefreshAt = null;
        return;
      }

      _isSyncingDriverLocation = true;
      try {
        final shouldRefreshOngoingOrderStatus = ongoingOrder != null &&
            !isCompletedReceiptStatus(ongoingOrder?.status) &&
            _normalizeOrderStatus(ongoingOrder?.status) != "cancelled" &&
            _normalizeOrderStatus(ongoingOrder?.status) != "failed";
        ApiResponse apiResponse = await taxiRequest.syncDriverLocationRequest();
        if (apiResponse.allGood) {
          final currentDriver = ongoingOrder?.driver;
          if (currentDriver == null) {
            _latestSyncedDriverLatLng = null;
            tempTimerDebug(
              "home.global_driver_sync",
              "tick_driver_missing",
              details: {
                "orderCode": orderCode,
                "shouldRefreshOngoingOrderStatus":
                    shouldRefreshOngoingOrderStatus,
              },
            );
            if (shouldRefreshOngoingOrderStatus) {
              unawaited(
                _refreshOngoingOrderFromSignal(
                  reason: "driver_sync_without_driver_status_check",
                  forceStop: forceStop,
                ),
              );
            }
            return;
          }
          final nextLat = apiResponse.body['lat'] is num
              ? (apiResponse.body['lat'] as num).toDouble()
              : double.tryParse("${apiResponse.body['lat']}") ?? 0.0;
          final nextLng = apiResponse.body['long'] is num
              ? (apiResponse.body['long'] as num).toDouble()
              : double.tryParse("${apiResponse.body['long']}") ?? 0.0;
          currentDriver.lat = nextLat;
          currentDriver.lng = nextLng;
          if (nextLat == 0.0 && nextLng == 0.0) {
            _latestSyncedDriverLatLng = null;
            return;
          }
          _latestSyncedDriverLatLng = gmaps.LatLng(
            nextLat,
            nextLng,
          );
          driverPositionRotation = apiResponse.body['rotation'] ?? 0;
          updateDriverMarkerPosition(
            _latestSyncedDriverLatLng!,
            rotationDegrees: driverPositionRotation,
          );
          if (shouldRefreshOngoingOrderStatus) {
            tempTimerDebug(
              "home.global_driver_sync",
              "tick_request_refresh",
              details: {
                "orderCode": orderCode,
                "reason": "driver_sync_status_check",
              },
            );
            if (_shouldTriggerOngoingOrderRefreshFromDriverSync(
              orderCode: orderCode,
            )) {
              _lastDriverSyncOrderRefreshAt = DateTime.now();
              unawaited(
                _refreshOngoingOrderFromSignal(
                  reason: "driver_sync_status_check",
                  forceStop: forceStop,
                ),
              );
            } else {
              tempTimerDebug(
                "home.global_driver_sync",
                "tick_skip_refresh_throttled",
                details: {
                  "instanceId": tempTimerInstanceId(globalTimer) ?? instanceId,
                  "orderCode": orderCode,
                  "reason": "driver_sync_status_check",
                },
              );
            }
          }
        } else {
          tempTimerDebug(
            "home.global_driver_sync",
            "tick_cancel_api_not_good",
            details: {
              "orderCode": orderCode,
            },
          );
          globalTimer?.cancel();
          globalTimer = null;
          _driverLocationSyncOrderCode = null;
          _latestSyncedDriverLatLng = null;
          _lastDriverSyncOrderRefreshAt = null;
        }
      } catch (_) {
        tempTimerDebug(
          "home.global_driver_sync",
          "tick_error",
          details: {
            "orderCode": orderCode,
          },
        );
      } finally {
        _isSyncingDriverLocation = false;
      }
    }

    unawaited(syncTick());
    globalTimer = Timer.periodic(
      Duration(
        seconds:
            AppStrings.homeSettingsObject?["ongoing_trip_sync_seconds"] ?? 5,
      ),
      (_) {
        unawaited(syncTick());
      },
    );
    if (globalTimer != null) {
      attachTempTimerInstanceId(globalTimer!, instanceId);
    }
  }

  void startListeningToUser() async {
    final userId = AuthService.currentUser?.id;
    if (userId == null ||
        (userUpdateStream != null && !userUpdateStream!.isPaused)) {
      return;
    }
    userUpdateStream = fbStore
        .collection("users")
        .doc("$userId")
        .snapshots()
        .listen(
      (event) async {
        if (disposed || AuthService.currentUser?.id != userId) return;
        final syncMarker = event.data()?["syncedAt"];
        final syncedAt = "$syncMarker";
        String userSyncedAt = StorageService.prefs?.getString(
              "userSyncedAt",
            ) ??
            "Not Yet Synced";
        try {
          if (userSyncedAt != syncedAt) {
            if (syncMarker != null) {
              unawaited(LoadViewModel().getLoadBalance());
            }
            final wasProvider = isBool(AuthService.currentUser?.isProvider);
            final fetchedUser = await authRequest.getUser();
            if (disposed || AuthService.currentUser?.id != userId) return;
            await AuthService().saveUserToStorage(
              jsonEncode(
                fetchedUser,
              ),
            );
            await AuthService.getUserFromStorage();
            try {
              final homeSettingsResponse =
                  await settingsRequest.homeSettingsRequest();
              await AppStrings.saveHomeSettingsToStorage(
                jsonEncode(homeSettingsResponse.body),
              );
              await AppStrings.getHomeSettingsFromStorage();

              final appSettingsResponse =
                  await settingsRequest.appSettingsRequest();
              await AppStrings.saveAppSettingsToStorage(
                jsonEncode(appSettingsResponse.body),
              );
              await AppStrings.getAppSettingsFromStorage();
              gBanners = await settingsRequest.bannersRequest();
            } catch (_) {}
            final isProvider = isBool(AuthService.currentUser?.isProvider);
            syncProviderPaymentMode();
            if (wasProvider || isProvider) {
              unawaited(_refreshBackendPartnerMarkup());
            }
            if (wasProvider != isProvider) {
              showAnalytics = false;
              clearAppliedPromo();
              calculateTotalAmount();
            }
            _syncDriverDistantFareNotifier();
            notifyListeners();
            StorageService.prefs?.setString("userSyncedAt", syncedAt);
            Get.forceAppUpdate();
          }
        } catch (e) {
          if ("$e".toLowerCase().contains("logged out")) {
            await AuthService().logout();
            return;
          }
        }
      },
    );
    try {
      if (!disposed && AuthService.currentUser?.id == userId) {
        await AuthService.ensureUserNameInFirestore();
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    ConnectionBannerService.connectionLost.removeListener(_onConnectionChange);
    if (identical(_activeHome, this)) _activeHome = null;
    _homeReady = false;
    _verification.reset();
    loadBalanceNotifier.removeListener(_onBalanceChanged);
    _cancelDelayedSignalRefreshTimer();
    globalTimer?.cancel();
    globalTimer = null;
    dbTimer?.cancel();
    orderUpdateStream?.cancel();
    userUpdateStream?.cancel();
    _driverLocationSyncOrderCode = null;
    _isSyncingDriverLocation = false;
    _latestSyncedDriverLatLng = null;
    driverDistantFareNotifier.dispose();
    promoCodeTEC.dispose();
    errandsNoteController.dispose();
    super.dispose();
  }

  String get providerDisplayPaymentMode => providerPaymentMode;

  void _sendAssignedErrandsNote(int? driverId) {
    final order = ongoingOrder;
    final code = order?.code?.trim() ?? '';
    final userId = AuthService.currentUser?.id;
    final note = activeErrandsNote;
    if (disposed || order == null || code.isEmpty || note == null ||
        driverId == null || driverId <= 0 || driverId == userId ||
        userId == null || (order.userId ?? order.user?.id) != userId) {
      return;
    }
    final chat = _buildUserChatEntity(assignedDriverId: driverId);
    if (chat == null || chat.mainUser?.id != '$userId') return;
    unawaited(_errandsChat.sendOnce(
      code: code,
      driverId: driverId,
      note: note,
      chat: chat,
      isCurrent: () => !disposed && AuthService.currentUser?.id == userId &&
          ongoingOrder?.code?.trim() == code && activeErrandsNote == note,
    ));
  }

  ChatEntity? _buildUserChatEntity({int? assignedDriverId}) {
    if (ongoingOrder == null) {
      return null;
    }

    final user = ongoingOrder?.user ?? AuthService.currentUser;
    final driver = ongoingOrder?.driver;
    final driverId = assignedDriverId ?? driver?.id;
    final peers = {
      '${user?.id}': PeerUser(
        id: '${user?.id}',
        name: user?.name ?? '',
        image: user?.photo ?? '',
      ),
      '$driverId': PeerUser(
        id: '$driverId',
        name: driver?.id == driverId ? driver?.name ?? '' : '',
        image: driver?.id == driverId ? driver?.photo ?? '' : '',
      ),
    };

    return ChatEntity(
      onMessageSent: (message, chatEntity) {
        unawaited(
          fbStore.collection("orders").doc(ongoingOrder?.code).update(
            {
              "driverSeen": false,
              "userMessage": message,
            },
          ).catchError((_) {}),
        );
        ChatService.sendChatMessage(
          message,
          chatEntity,
        );
      },
      mainUser: peers['${user?.id}'],
      peers: peers,
      path: 'orders/${ongoingOrder?.code}/customerDriver/chats',
      title: "Chat with driver",
    );
  }

  Future<void> sendQuickChatMessage(
    String message, {
    bool isRequestCancellation = false,
    bool openChatAfter = false,
  }) async {
    final trimmedMessage = message.trim();
    if (isSendingQuickChat || trimmedMessage.isEmpty || ongoingOrder == null) {
      return;
    }
    final isCancellationRequest =
        isRequestCancellation || isRequestCancellationMessage(trimmedMessage);
    if (isCancellationRequest && (bookingActionsPaused || hasAcceptedCancelRequest)) {
      return;
    }

    final chatEntity = _buildUserChatEntity();
    if (chatEntity == null) {
      return;
    }

    bookingProbe((p) => p.emit(TracePoint.quickChat, order: ongoingOrder));
    if (isCancellationRequest) {
      bookingProbe((p) => p.emit(TracePoint.cancelChat, order: ongoingOrder));
    }
    isSendingQuickChat = true;
    notifyListeners();
    try {
      await fbStore.collection("orders").doc(ongoingOrder?.code).update(
        {
          "userSeen": true,
          "driverSeen": false,
          "userMessage": trimmedMessage,
          if (isCancellationRequest) "cancel_request_status": "pending",
        },
      );
      _acknowledgeHomeChatPreviewLocally();
      notifyListeners();

      final chatRef = fbStore.collection("${chatEntity.path}/Activity");
      final chatMessage = ChatMessage(
        text: trimmedMessage,
        user: chatEntity.mainUser!.toChatUser(),
        createdAt: DateTime.now().toUtc(),
      );

      await chatRef.doc().set(Chat.jsonFrom(chatMessage)).timeout(
            const Duration(seconds: 30),
          );
      chatEntity.onMessageSent(
        trimmedMessage,
        chatEntity,
      );
      if (openChatAfter && !isChatViewOpen) {
        await chatDriver();
      }
    } finally {
      isSendingQuickChat = false;
      notifyListeners();
    }
  }

  Future<void> updateRequestCancellationStatus(
    String status, {
    bool openChatAfter = false,
  }) async {
    if (bookingActionsPaused) return;
    if (ongoingOrder == null || isUpdatingRequestCancellation) {
      return;
    }

    bookingProbe(
      (p) =>
          p.emit(TracePoint.cancelReply, order: ongoingOrder, signal: status),
    );
    isUpdatingRequestCancellation = true;
    notifyListeners();
    try {
      await fbStore.collection("orders").doc(ongoingOrder?.code).update(
        {
          "cancel_request_status": status,
          "userSeen": true,
        },
      );
      bookingProbe(
        (p) => p.emit(
          TracePoint.cancelReplySent,
          order: ongoingOrder,
          signal: status,
        ),
      );
      _acknowledgeHomeChatPreviewLocally();

      final chatEntity = _buildUserChatEntity();
      if (chatEntity != null) {
        final currentUserName =
            (AuthService.currentUser?.name ?? "User").trim();
        final otherParticipantName =
            (ongoingOrder?.driver?.name ?? "Driver").trim();
        final chatRef = fbStore.collection("${chatEntity.path}/Activity");
        final chatMessage = ChatMessage(
          text:
              "$currentUserName $status $otherParticipantName's cancel request!",
          user: chatEntity.mainUser!.toChatUser(),
          createdAt: DateTime.now().toUtc(),
        );

        await chatRef.doc().set(Chat.jsonFrom(chatMessage)).timeout(
              const Duration(seconds: 30),
            );
        chatEntity.onMessageSent(
          chatMessage.text,
          chatEntity,
        );
      }
      if (openChatAfter && !isChatViewOpen) {
        await chatDriver();
      }
    } finally {
      isUpdatingRequestCancellation = false;
      notifyListeners();
    }
  }

  Future<void> chatDriver() async {
    await waitForLoadingDialogToClose();
    if (ongoingOrder == null || Get.context == null) {
      return;
    }
    setChatViewOpen(true);
    notifyListeners();
    unawaited(
      fbStore.collection("orders").doc(ongoingOrder?.code).update(
        {
          "userSeen": true,
        },
      ).catchError((_) {}),
    );
    _acknowledgeHomeChatPreviewLocally();
    notifyListeners();
    final chatEntity = _buildUserChatEntity();
    if (chatEntity == null) {
      setChatViewOpen(false);
      return;
    }
    await Navigator.push(
      Get.context!,
      PageRouteBuilder(
        reverseTransitionDuration: Duration.zero,
        transitionDuration: Duration.zero,
        pageBuilder: (
          context,
          a,
          b,
        ) =>
            ChatView(
          chatEntity,
          ongoingOrder!,
        ),
      ),
    );
    setChatViewOpen(false);
  }
}
