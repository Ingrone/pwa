import 'package:pwa/services/notification_delivery_guard.dart';
import 'package:pwa/view_models/home.vm.dart' show HomeViewModel;
import 'package:pwa/services/booking_diagnostics.dart';
// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use

import 'dart:async';
import 'dart:html' as html;
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:pwa/constants/strings.dart';
import 'package:pwa/services/auth.service.dart';
import 'package:pwa/services/storage.service.dart';
import 'package:pwa/utils/data.dart';
import 'package:pwa/utils/booking_text.dart';
import 'package:pwa/utils/functions.dart';

class PushService {
  static final _displayGuard = NotificationDeliveryGuard();
  static const String _serviceWorkerPath = '/firebase-messaging-sw.js';
  static const String _defaultNotificationTitle = 'Ka-TODA!';
  static const String _defaultNotificationBody =
      'You have received a notification.';
  static const String _vapidKey =
      'BCJv0HXIqVrKjbGIYEjbhOgE1T7oct4lEnki_gN6cOKE36THwLL7k_RK4vf_saUkLPp2g-pL9bsCyAyIZnCG86Q';

  static StreamSubscription<RemoteMessage>? _messageSubscription;
  static StreamSubscription<String>? _tokenRefreshSubscription;
  static Timer? _syncRetryTimer;
  static int _syncRetryAttempt = 0;

  static void _notifDebug(String message) {
    unawaited(
      appendNotificationDiagnosticLog(
        source: 'push_web',
        message: message,
      ),
    );
  }

  static String _cleanNotificationText(Object? value) {
    final text = '${value ?? ''}'.trim();
    return text.toLowerCase() == 'null' ? '' : text;
  }

  static String _caseInsensitiveMessageDataValue(
    Map<String, dynamic> data,
    List<String> candidateKeys,
  ) {
    if (data.isEmpty || candidateKeys.isEmpty) {
      return '';
    }
    final normalizedCandidates =
        candidateKeys.map((key) => key.trim().toLowerCase()).toSet();
    for (final entry in data.entries) {
      final normalizedKey = entry.key.trim().toLowerCase();
      if (!normalizedCandidates.contains(normalizedKey)) {
        continue;
      }
      final cleaned = _cleanNotificationText(entry.value);
      if (cleaned.isNotEmpty) {
        return cleaned;
      }
    }
    return '';
  }

  static String _parseNotificationBody(String body) {
    final parsed = formatBookingNotification(body);
    _notifDebug('web parse body raw=$body parsed=$parsed');
    return parsed;
  }

  static String _parseNotificationTitle(String title) {
    final parsed = formatBookingNotification(title);
    final normalizedTitle =
        parsed.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();
    if (normalizedTitle.contains('ride status update')) {
      _notifDebug('web parse title matched ride status update raw=$title');
      return 'Booking Update';
    }
    _notifDebug('web parse title raw=$title parsed=$parsed');
    return parsed.trim();
  }

  static Future<void> initialize() async {
    _notifDebug(
      'web initialize start supported=${isWebPushLikelySupported()} '
      'loggedIn=${AuthService.isLoggedIn()} review=${AuthService.inReviewMode()}',
    );
    if (!isWebPushLikelySupported()) {
      _notifDebug('web initialize skipped unsupported');
      return;
    }
    await _registerServiceWorker();
    await _enableAutoInit();
    _attachForegroundListener();
    _attachTokenRefreshListener();
    await syncTokenWithServer(requestPermission: false);
    _notifDebug('web initialize complete');
  }

  static Future<void> requestNotificationPermissionsIfNeeded() async {
    _notifDebug(
      'web request permission start supported=${isWebPushLikelySupported()}',
    );
    if (!isWebPushLikelySupported()) {
      _notifDebug('web request permission skipped unsupported');
      return;
    }
    final permission = await _resolvePermission(
      requestPermission: true,
    );
    _notifDebug('web request permission resolved=$permission');
    if (permission != 'granted') {
      return;
    }
    unawaited(
      syncTokenWithServer(
        requestPermission: false,
        forceSync: true,
      ),
    );
  }

  static Future<void> syncTokenWithServer({
    bool requestPermission = false,
    bool forceSync = false,
  }) async {
    if (!isWebPushLikelySupported()) {
      _notifDebug('web sync token skipped unsupported');
      return;
    }
    try {
      _notifDebug(
        'web sync token start requestPermission=$requestPermission '
        'forceSync=$forceSync loggedIn=${AuthService.isLoggedIn()}',
      );
      final permission = await _resolvePermission(
        requestPermission: requestPermission,
      );
      _notifDebug('web notification permission=$permission');
      if (permission != 'granted') {
        _notifDebug('web sync token stop permission=$permission');
        return;
      }

      final token = await FirebaseMessaging.instance.getToken(
        vapidKey: _vapidKey,
      );
      if (token == null || token.isEmpty) {
        _notifDebug('web sync token stop missing fcm token');
        _scheduleSyncRetry(
          requestPermission: false,
          forceSync: true,
        );
        return;
      }

      fcmToken = token;
      _notifDebug('web fcm token ready length=${token.length}');
      final topicSignature = _topicSignature();
      if (!forceSync && !_shouldSync(token, topicSignature)) {
        _notifDebug('web sync token skipped unchanged topics=$topicSignature');
        return;
      }
      _notifDebug('web sync token will subscribe topics=$topicSignature');
      final syncedToServer = await subscribeToServer();
      if (!syncedToServer) {
        _notifDebug('web sync token stop server subscribe failed');
        _scheduleSyncRetry(
          requestPermission: false,
          forceSync: true,
        );
        return;
      }
      await _rememberSyncedState(token, topicSignature);
      _clearSyncRetryState();
      _notifDebug('web sync token complete topics=$topicSignature');
    } catch (e) {
      _notifDebug('web sync token failed error=$e');
      _scheduleSyncRetry(
        requestPermission: false,
        forceSync: true,
      );
      // Keep web push sync non-blocking.
    }
  }

  static Future<void> _enableAutoInit() async {
    try {
      await FirebaseMessaging.instance.setAutoInitEnabled(true);
    } catch (_) {}
  }

  static void _attachForegroundListener() {
    _notifDebug(
        'web foreground listener attaching existing=${_messageSubscription != null}');
    _messageSubscription ??= FirebaseMessaging.onMessage.listen(
      (RemoteMessage message) {
      bookingProbe((p) => p.notification(TracePoint.pushForeground, message));
        unawaited(HomeViewModel.recoverBookingChat(message.data));
        _notifDebug(
          'web receive foreground messageId=${message.messageId} '
          'sentTime=${message.sentTime} chat=${message.data['is_chat'] == '1'}',
        );
        final rawTitle = _cleanNotificationText(
          _caseInsensitiveMessageDataValue(
            message.data,
            const [
              'title',
              'notification_title',
              'heading',
              'subject',
            ],
          ).ifEmpty(
            _cleanNotificationText(message.notification?.title),
          ),
        );
        final rawBody = _cleanNotificationText(
          _caseInsensitiveMessageDataValue(
            message.data,
            const [
              'body',
              'notification_body',
              'message',
              'content',
              'text',
            ],
          ).ifEmpty(
            _cleanNotificationText(message.notification?.body),
          ),
        );
        final title = rawTitle.isEmpty
            ? _defaultNotificationTitle
            : _parseNotificationTitle(rawTitle);
        final body = rawBody.isEmpty
            ? _defaultNotificationBody
            : _parseNotificationBody(rawBody);
        final id = message.messageId?.trim();
        final key = id == null || id.isEmpty ? null : '${AuthService.currentUser?.id}:$id';
        final ticket = key == null ? null : _displayGuard.reserve(key);
        if (key != null && ticket == null) return;
        try {
          html.Notification(title, body: body, icon: '/icons/webiconsmall.png');
          _notifDebug('web notification request returned');
        } catch (error) {
          if (key != null && ticket != null) _displayGuard.failed(key, ticket);
          _notifDebug('web notification request failed ${error.runtimeType}');
        }
      },
    );
  }

  static void _attachTokenRefreshListener() {
    _notifDebug(
      'web token refresh listener attaching existing=${_tokenRefreshSubscription != null}',
    );
    _tokenRefreshSubscription ??=
        FirebaseMessaging.instance.onTokenRefresh.listen(
      (String token) async {
            bookingProbe(
              (p) => p.emit(TracePoint.tokenRefreshed, flag: token.isNotEmpty),
            );
        if (token.isEmpty) {
          _notifDebug('web token refresh empty token');
          return;
        }
        _notifDebug('web token refresh length=${token.length}');
        fcmToken = token;
        await syncTokenWithServer(forceSync: true);
      },
      onError: (Object error) {
        _notifDebug('web token refresh listener error=$error');
        // Token refresh failures are ignored until next sync attempt.
      },
    );
  }

  static Future<void> _registerServiceWorker() async {
    if (!isWebPushLikelySupported()) {
      _notifDebug('web service worker register skipped unsupported');
      return;
    }
    if (html.window.navigator.serviceWorker == null) {
      _notifDebug('web service worker register skipped unavailable');
      return;
    }
    try {
      await html.window.navigator.serviceWorker!.register(_serviceWorkerPath);
      bookingProbe((p) => p.emit(TracePoint.workerRegistered));
      _notifDebug('web service worker registered path=$_serviceWorkerPath');
    } catch (e) {
      bookingProbe((p) => p.emit(TracePoint.workerFailed));
      _notifDebug('web service worker register failed error=$e');
      // Service worker registration is best-effort only.
    }
  }

  static void _scheduleSyncRetry({
    required bool requestPermission,
    required bool forceSync,
  }) {
    if (_syncRetryAttempt >= 6) {
      tempTimerDebug("push_web.sync_retry", "skip_max_attempts");
      return;
    }
    if (_syncRetryTimer?.isActive == true) {
      tempTimerDebug(
        "push_web.sync_retry",
        "skip_existing_active",
        details: {
          "instanceId": tempTimerInstanceId(_syncRetryTimer),
        },
      );
      return;
    }

    const retryDelays = <Duration>[
      Duration(seconds: 2),
      Duration(seconds: 4),
      Duration(seconds: 8),
      Duration(seconds: 15),
      Duration(seconds: 30),
      Duration(minutes: 1),
    ];
    final delay = retryDelays[_syncRetryAttempt];
    _syncRetryAttempt += 1;
    final instanceId = nextTempTimerInstanceId("push_web.sync_retry");
    tempTimerDebug(
      "push_web.sync_retry",
      "schedule",
      details: {
        "instanceId": instanceId,
        "attempt": _syncRetryAttempt,
        "delayMs": delay.inMilliseconds,
      },
    );
    _syncRetryTimer = Timer(delay, () {
      _syncRetryTimer = null;
      tempTimerDebug(
        "push_web.sync_retry",
        "fire",
        details: {
          "instanceId": instanceId,
          "attempt": _syncRetryAttempt,
        },
      );
      unawaited(
        syncTokenWithServer(
          requestPermission: requestPermission,
          forceSync: forceSync,
        ),
      );
    });
  }

  static void _clearSyncRetryState() {
    if (_syncRetryTimer != null) {
      tempTimerDebug(
        "push_web.sync_retry",
        "cancel_clear",
        details: {
          "instanceId": tempTimerInstanceId(_syncRetryTimer),
        },
      );
    }
    _syncRetryTimer?.cancel();
    _syncRetryTimer = null;
    _syncRetryAttempt = 0;
  }

  static Future<String> _resolvePermission({
    required bool requestPermission,
  }) async {
    final current = html.Notification.permission ?? 'default';
    _notifDebug(
      'web resolve permission current=$current requestPermission=$requestPermission',
    );
    if (!requestPermission || current == 'granted' || current == 'denied') {
      return current;
    }
    final requested = await html.Notification.requestPermission();
    _notifDebug('web requested permission result=$requested');
    return requested;
  }

  static bool _shouldSync(String token, String topicSignature) {
    final prefs = StorageService.prefs;
    final lastToken = prefs?.getString(AppStrings.lastPushToken);
    final lastTopics = prefs?.getString(AppStrings.lastPushTopicSignature);
    return lastToken != token || lastTopics != topicSignature;
  }

  static Future<void> _rememberSyncedState(
    String token,
    String topicSignature,
  ) async {
    await StorageService.prefs?.setString(AppStrings.lastPushToken, token);
    await StorageService.prefs?.setString(
      AppStrings.lastPushTopicSignature,
      topicSignature,
    );
  }

  static String _topicSignature() {
    final topics = AuthService.isLoggedIn()
        ? (StorageService.prefs?.getStringList('topics') ?? [])
        : <String>['all'];
    final normalized = [...topics]..sort();
    return normalized.join(',');
  }
}

extension on String {
  String ifEmpty(String fallback) => isEmpty ? fallback : this;
}
