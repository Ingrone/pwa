import 'dart:async';
import 'package:get/get.dart';
import 'package:pwa/utils/data.dart';
import 'package:stacked/stacked.dart';
import 'package:pwa/utils/functions.dart';
import 'package:pwa/requests/load.request.dart';
import 'package:pwa/services/auth.service.dart';
import 'package:pwa/models/load_transaction.model.dart';

class LoadViewModel extends BaseViewModel {
  int queryPage = 1;
  final _partnerMarkupSubscriptions = <StreamSubscription<dynamic>>[];
  int _partnerMarkupRequest = 0;

  LoadRequest loadRequest = LoadRequest();
  List<LoadTransaction> loadTransactions = [];
  double claimablePartnerMarkupAmount = 0;
  double pendingCashMarkupAmount = 0;
  double availableClaimableMarkupAmount = 0;
  double claimedPartnerMarkupAmount = 0;
  double deductibleDriverMarkupAmount = 0;
  double deductedDriverMarkupAmount = 0;
  bool hasPartnerMarkup = false;
  bool hasDriverMarkup = false;
  List<Map<String, dynamic>> markupTransactions = [];

  bool get hasMarkupHistoryAccess =>
      hasPartnerMarkup || hasDriverMarkup || markupTransactions.isNotEmpty;

  bool get _showsPartnerMarkup =>
      hasPartnerMarkup || isBool(AuthService.currentUser?.isProvider);

  String get markupBalanceLabel =>
      _showsPartnerMarkup ? "Claimable" : "Deductible";

  String get markupSettledLabel => _showsPartnerMarkup ? "Claimed" : "Deducted";

  double get markupBalanceAmount => _showsPartnerMarkup
      ? claimablePartnerMarkupAmount
      : deductibleDriverMarkupAmount;

  double get markupSettledAmount => _showsPartnerMarkup
      ? claimedPartnerMarkupAmount
      : deductedDriverMarkupAmount;

  void initialise() async {
    _listenForPartnerMarkupUpdates();
    unawaited(refreshPartnerMarkupHistory());
    await getLoadBalance();
    await getLoadTransactions();
  }

  void _listenForPartnerMarkupUpdates() {
    final userId = AuthService.currentUser?.id;
    if (userId == null || _partnerMarkupSubscriptions.isNotEmpty) return;

    const signals = {"users": "syncedAt", "drivers": "updated_at"};
    for (final signal in signals.entries) {
      _partnerMarkupSubscriptions.add(fbStore
          .collection(signal.key)
          .doc("$userId")
          .snapshots()
          .map((snapshot) => snapshot.data()?[signal.value])
          .distinct()
          .listen((timestamp) {
        if (timestamp != null &&
            !disposed &&
            AuthService.currentUser?.id == userId) {
          unawaited(refreshPartnerMarkupHistory());
          unawaited(_refreshLoadAfterMarkup());
        }
      }, onError: (Object _) {
        // The screen can still load and refresh from the backend.
      }));
    }
  }

  Future<void> _refreshLoadAfterMarkup() async {
    await getLoadBalance();
    if (!disposed) await getLoadTransactions();
  }

  int _markupPage = 1;
  bool hasMoreMarkup = false;
  bool isLoadingMoreMarkup = false;

  Future<void> loadMoreMarkup() async {
    if (!hasMoreMarkup || isLoadingMoreMarkup) return;
    isLoadingMoreMarkup = true;
    notifyListeners();
    await refreshPartnerMarkupHistory(append: true);
  }

  Future<void> refreshPartnerMarkupHistory({bool append = false}) async {
    final request = ++_partnerMarkupRequest;
    final page = append ? _markupPage + 1 : 1;
    if (!append) isLoadingMoreMarkup = false;
    final userId = AuthService.currentUser?.id;
    if (userId == null) {
      hasPartnerMarkup = false;
      hasDriverMarkup = false;
      claimablePartnerMarkupAmount = 0;
      pendingCashMarkupAmount = 0;
      availableClaimableMarkupAmount = 0;
      claimedPartnerMarkupAmount = 0;
      deductibleDriverMarkupAmount = 0;
      deductedDriverMarkupAmount = 0;
      markupTransactions = [];
      notifyListeners();
      return;
    }

    try {
      final data = await loadRequest.bookingMarkup(page: page, paymentMode: 'cash');
      if (disposed ||
          request != _partnerMarkupRequest ||
          AuthService.currentUser?.id != userId) {
        return;
      }
      final partner = data["partner"] as Map<String, dynamic>?;
      final driver = data["driver"] as Map<String, dynamic>?;
      hasPartnerMarkup = partner != null;
      hasDriverMarkup = driver != null;
      claimablePartnerMarkupAmount =
          (partner?["claimable_amount"] as num?)?.toDouble() ?? 0;
      pendingCashMarkupAmount =
          (partner?["pending_cash_correction_amount"] as num?)?.toDouble() ?? 0;
      availableClaimableMarkupAmount =
          (partner?["available_claimable_amount"] as num?)?.toDouble() ??
              claimablePartnerMarkupAmount;
      claimedPartnerMarkupAmount =
          (partner?["claimed_amount"] as num?)?.toDouble() ?? 0;
      deductedDriverMarkupAmount =
          (driver?["deducted_amount"] as num?)?.toDouble() ?? 0;
      deductibleDriverMarkupAmount =
          (driver?["deductible_amount"] as num?)?.toDouble() ?? 0;
      final pagination = data["pagination"] as Map?;
      _markupPage = page;
      hasMoreMarkup = page < ((pagination?["last_page"] as num?) ?? page);
      final entries = (data["entries"] as List)
          .map((entry) => Map<String, dynamic>.from(entry as Map))
          .toList();
      markupTransactions = append ? [...markupTransactions, ...entries] : entries;
      notifyListeners();
    } catch (_) {
      // Keep the last loaded markup while the service is unavailable.
    } finally {
      if (!disposed && request == _partnerMarkupRequest && AuthService.currentUser?.id == userId) {
        isLoadingMoreMarkup = false;
        notifyListeners();
      }
    }
  }

  Future<void> getLoadBalance() async {
    final request = beginBalanceRequest();
    setBusy(true);
    try {
      final balance = await loadRequest.loadBalanceRequest();
      publishBalance(request, balance);
      Get.forceAppUpdate();
    } catch (_) {}
    setBusy(false);
  }

  getLoadTransactions({
    bool initialLoading = true,
  }) async {
    if (initialLoading) {
      setBusy(true);
      queryPage = 1;
    } else {
      queryPage = queryPage + 1;
    }
    try {
      final mLoadTransactions = await loadRequest.loadTransactions(
        page: queryPage,
      );
      if (initialLoading) {
        loadTransactions = mLoadTransactions;
      } else {
        loadTransactions.addAll(mLoadTransactions);
      }
      clearErrors();
    } catch (e) {
      setError(e);
    }
    setBusy(false);
  }

  initiateLoadTopUp(String amount) async {
    final pendingExternalWindow =
        GetPlatform.isWeb ? prepareExternalUrlWindow() : null;
    try {
      final link = await loadRequest.loadTopupRequest(amount);
      if (GetPlatform.isWeb) {
        await navigatePreparedExternalUrl(
          pendingExternalWindow,
          link,
        );
        return;
      }
      openWebview(
        "Buy Load",
        link,
        isFromWallet: true,
      );
    } catch (error) {
      closePreparedExternalUrl(pendingExternalWindow);
      // Top-up launch failures are intentionally ignored here.
    }
  }
  @override
  void dispose() {
    for (final subscription in _partnerMarkupSubscriptions) {
      unawaited(subscription.cancel());
    }
    super.dispose();
  }

}
