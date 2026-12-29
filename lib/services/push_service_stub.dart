import 'package:pwa/view_models/home.vm.dart' show HomeViewModel;
import 'package:pwa/services/notification_delivery_guard.dart';
import 'package:shorebird_code_push/shorebird_code_push.dart' show ShorebirdUpdater;
import 'package:pwa/services/booking_diagnostics.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:ui' as ui;
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:pwa/constants/strings.dart';
import 'package:pwa/firebase_options.dart';
import 'package:pwa/services/auth.service.dart';
import 'package:pwa/services/storage.service.dart';
import 'package:pwa/utils/data.dart';
import 'package:pwa/utils/booking_text.dart';
import 'package:pwa/utils/functions.dart';

final FlutterLocalNotificationsPlugin _flutterLocalNotificationsPlugin =
    FlutterLocalNotificationsPlugin();
const String _androidNotificationIcon = 'ic_notification';

const AndroidNotificationChannel _basicNotificationChannel =
    AndroidNotificationChannel(
  'basic_channel',
  'Basic Notifications',
  description: 'General customer notifications',
  importance: Importance.max,
  playSound: true,
  sound: RawResourceAndroidNotificationSound('sound'),
);

const AndroidNotificationChannel _bookingNotificationChannel =
    AndroidNotificationChannel(
  'booking_channel',
  'Booking Notifications',
  description: 'Ride and booking updates',
  importance: Importance.max,
  playSound: true,
  sound: RawResourceAndroidNotificationSound('alert'),
);
const String _basicDarwinNotificationSound = 'sound.wav';
const String _bookingDarwinNotificationSound = 'alert.wav';
const String _pendingOpenedNotificationPayloadStorageKey =
    'pending_opened_notification_payload';
const String _defaultNotificationTitle = 'Ka-TODA!';
const String _defaultNotificationBody = 'You have received a notification.';
final _deliveryGuard = NotificationDeliveryGuard();

// Test-build milestones only. Never pass payloads, tokens or exception text.
void _iosTrace(String stage) {
  if (!const bool.fromEnvironment('PT_NOTIFICATION_QA') ||
      defaultTargetPlatform != TargetPlatform.iOS) {
    return;
  }
  try {
    unawaited(appendNotificationDiagnosticLog(
      source: 'ios_push_qa',
      message: stage,
    ).catchError((Object _) {}));
  } catch (_) {}
}

void _notifDebug(String message) {
  unawaited(
    appendNotificationDiagnosticLog(
      source: 'push_mobile_${defaultTargetPlatform.name}',
      message: message,
    ).catchError((Object _) {}),
  );
}

String _cleanNotificationText(Object? value) {
  final text = '${value ?? ''}'.trim();
  return text.toLowerCase() == 'null' ? '' : text;
}

String _caseInsensitiveMessageDataValue(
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

String _notificationDedupeKey(RemoteMessage message) {
  final messageId = message.messageId?.trim();
  if (messageId != null && messageId.isNotEmpty) {
    return 'id:$messageId';
  }

  final orderedData = Map<String, dynamic>.fromEntries(
    message.data.entries.toList()
      ..sort(
        (left, right) => left.key.compareTo(right.key),
      ),
  );
  return 'payload:${jsonEncode(orderedData)}|'
      '${message.notification?.title ?? ''}|'
      '${message.notification?.body ?? ''}';
}

String? _notificationTitleFromMessage(RemoteMessage message) {
  final title = _cleanNotificationText(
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
  if (title.isEmpty) {
    return _defaultNotificationTitle;
  }
  return _parseNotificationTitle(title);
}

String _parseNotificationTitle(String title) {
  final parsed = formatBookingNotification(title);
  final normalizedTitle =
      parsed.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();
  if (normalizedTitle.contains('ride status update')) {
    return 'Booking Update';
  }
  return parsed;
}

String? _notificationBodyFromMessage(RemoteMessage message) {
  final body = _cleanNotificationText(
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
  return body.isEmpty ? _defaultNotificationBody : _parseNotificationBody(body);
}

String _parseNotificationBody(String body) {
  final parsed = formatBookingNotification(body);
  return parsed;
}

bool _isRideStatusUpdate(RemoteMessage message) {
  final explicitChannel = _caseInsensitiveMessageDataValue(
    message.data,
    const [
      'channel_id',
      'channel',
      'android_channel_id',
      'notification_channel',
    ],
  ).trim().toLowerCase();
  if (explicitChannel == _bookingNotificationChannel.id) {
    _notifDebug('channel decision booking explicit');
    return true;
  }
  if (explicitChannel == _basicNotificationChannel.id) {
    _notifDebug('channel decision basic explicit');
    return false;
  }

  final title = '${message.data['title'] ?? message.notification?.title ?? ''}'
      .toLowerCase()
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  final isBooking = title.contains('ride status update');
  _notifDebug(
      'channel decision titleFallback=$isBooking');
  return isBooking;
}

extension on String {
  String ifEmpty(String fallback) => isEmpty ? fallback : this;
}

@pragma('vm:entry-point')
Future<void> _handleLocalNotificationResponse(
  NotificationResponse response,
) async {
  final payload = response.payload;
  if (payload == null || payload.trim().isEmpty) {
    return;
  }
  try {
    final decoded = jsonDecode(payload);
    if (decoded is Map) {
      await PushService.recordOpenedNotificationPayload(
        Map<String, dynamic>.from(decoded),
        source: 'local_notification_response',
      );
    }
  } catch (_) {}
}

@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  var stage = 'entry';
  _iosTrace('background.entry');
  try {
    _notifDebug(
      'receive background messageId=${message.messageId} '
      'sentTime=${message.sentTime} ttl=${message.ttl} '
      'chat=${message.data['is_chat'] == '1'}',
    );
    stage = 'binding';
    WidgetsFlutterBinding.ensureInitialized();
    stage = 'registrant';
    // FCM uses the root isolate on iOS. Android starts a separate isolate.
    if (ui.RootIsolateToken.instance == null) {
      ui.DartPluginRegistrant.ensureInitialized();
    }
    _iosTrace('background.registrantReady');
    stage = 'firebase';
    try {
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );
      _notifDebug('background firebase initialized');
    } catch (e) {
      _iosTrace('background.firebaseError ${e.runtimeType}');
      _notifDebug('background firebase init ignored error=${e.runtimeType}');
    }
    stage = 'prefs';
    await StorageService.getPrefs();
    bookingProbe((p) {
      final trace = p.notification(TracePoint.pushBackground, message);
      unawaited(p.observeBackgroundPatch(trace,
          () async => (await ShorebirdUpdater().readCurrentPatch())?.number));
    });
    _notifDebug('background prefs ready');
    stage = 'localDisplay';
    await PushService.showLocalNotification(message);
    _notifDebug('background handler complete messageId=${message.messageId}');
    _iosTrace('background.complete');
  } catch (error) {
    _iosTrace('background.failed $stage ${error.runtimeType}');
    rethrow;
  }
}

class PushService {
  static StreamSubscription<RemoteMessage>? _messageSubscription;
  static StreamSubscription<String>? _tokenRefreshSubscription;
  static StreamSubscription<RemoteMessage>? _messageOpenedSubscription;
  static bool _localNotificationsInitialized = false;
  static bool _hasRequestedRuntimePermissions = false;
  static Timer? _syncRetryTimer;
  static int _syncRetryAttempt = 0;

  static Future<void> initialize() async {
    _notifDebug(
      'initialize start platform=$defaultTargetPlatform '
      'review=${AuthService.inReviewMode()} loggedIn=${AuthService.isLoggedIn()}',
    );
    await _ensureLocalNotificationsInitialized();
    await _enableAutoInit();
    await _configureForegroundPresentation();
    _attachForegroundListener();
    _attachOpenListener();
    _attachTokenRefreshListener();
    await _restorePendingOpenedNotificationPayload();
    await _handleInitialRemoteMessage();
    _notifDebug('background handler attaching');
    FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);
    _iosTrace('registered');
    unawaited(
      _warmUpMobileMessaging().catchError((Object error) {
        _notifDebug('warm up failed error=${error.runtimeType}');
      }),
    );
    unawaited(
      syncTokenWithServer(requestPermission: false).catchError((Object error) {
        _notifDebug('initial sync failed error=${error.runtimeType}');
      }),
    );
    _notifDebug('initialize complete');
  }

  static Future<void> _configureForegroundPresentation() async {
    if (kIsWeb) {
      return;
    }

    try {
      await FirebaseMessaging.instance
          .setForegroundNotificationPresentationOptions(
        alert: true,
        badge: true,
        sound: true,
      );
      _notifDebug('foreground presentation configured');
    } catch (_) {}
  }

  static Future<void> _warmUpMobileMessaging() async {
    if (kIsWeb) {
      return;
    }
    _notifDebug('warm up start');
    await _waitForAPNSToken();
    _notifDebug('warm up subscribe topic=all');
    await AuthService().subscribeToTopic('all');
    _notifDebug('warm up complete');
  }

  static Future<void> requestNotificationPermissionsIfNeeded() async {
    if (_hasRequestedRuntimePermissions) {
      _notifDebug('request runtime notification permissions skipped already');
      return;
    }
    _hasRequestedRuntimePermissions = true;
    _notifDebug('request runtime notification permissions');
    await _requestDevicePermissions();
    await syncTokenWithServer(forceSync: true);
  }

  static Future<void> syncTokenWithServer({
    bool requestPermission = false,
    bool forceSync = false,
  }) async {
    try {
      _notifDebug(
        'sync token start requestPermission=$requestPermission '
        'forceSync=$forceSync platform=$defaultTargetPlatform '
        'review=${AuthService.inReviewMode()} loggedIn=${AuthService.isLoggedIn()}',
      );
      if (requestPermission) {
        await _requestDevicePermissions();
      }

      if (defaultTargetPlatform == TargetPlatform.iOS) {
        final apnsToken = await _waitForAPNSToken();
        if (apnsToken == null || apnsToken.isEmpty) {
          _notifDebug('sync token stop missing APNs token');
          _scheduleSyncRetry(
            requestPermission: false,
            forceSync: true,
          );
          return;
        }
      }

      final token = await FirebaseMessaging.instance.getToken();
      if (token == null || token.isEmpty) {
        _notifDebug('sync token stop missing FCM token');
        _scheduleSyncRetry(
          requestPermission: false,
          forceSync: true,
        );
        return;
      }

      fcmToken = token;
      _notifDebug('fcm token ready length=${token.length}');
      final topicSignature = _topicSignature();
      if (!forceSync && !_shouldSync(token, topicSignature)) {
        _notifDebug('sync token skipped unchanged topics=$topicSignature');
        return;
      }
      _notifDebug('sync token will subscribe topics=$topicSignature');
      final syncedToServer = await subscribeToServer();
      if (!syncedToServer) {
        _notifDebug('sync token stop server subscribe failed');
        _scheduleSyncRetry(
          requestPermission: false,
          forceSync: true,
        );
        return;
      }
      await _rememberSyncedState(token, topicSignature);
      _clearSyncRetryState();
      _notifDebug('sync token complete topics=$topicSignature');
    } catch (e) {
      _notifDebug('sync token failed error=${e.runtimeType}');
      _scheduleSyncRetry(
        requestPermission: false,
        forceSync: true,
      );
      // Keep push sync non-blocking.
    }
  }

  static Future<void> _enableAutoInit() async {
    try {
      await FirebaseMessaging.instance.setAutoInitEnabled(true);
    } catch (_) {}
  }

  static void _scheduleSyncRetry({
    required bool requestPermission,
    required bool forceSync,
  }) {
    if (_syncRetryAttempt >= 6) {
      tempTimerDebug("push_stub.sync_retry", "skip_max_attempts");
      return;
    }
    if (_syncRetryTimer?.isActive == true) {
      tempTimerDebug(
        "push_stub.sync_retry",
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
    final instanceId = nextTempTimerInstanceId("push_stub.sync_retry");
    tempTimerDebug(
      "push_stub.sync_retry",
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
        "push_stub.sync_retry",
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
        "push_stub.sync_retry",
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

  static Future<String?> _waitForAPNSToken() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) {
      return null;
    }

    for (var attempt = 0; attempt < 8; attempt++) {
      try {
        final token = await FirebaseMessaging.instance.getAPNSToken();
        if (token != null && token.isNotEmpty) {
          _notifDebug(
              'apns token ready attempt=$attempt length=${token.length}');
          return token;
        }
      } catch (e) {
        _notifDebug('apns token attempt error attempt=$attempt error=${e.runtimeType}');
      }
      _notifDebug('apns token waiting attempt=$attempt');
      await Future<void>.delayed(const Duration(milliseconds: 350));
    }
    _notifDebug('apns token unavailable after retries');
    return null;
  }

  static Future<void> _ensureLocalNotificationsInitialized() async {
    if (_localNotificationsInitialized) {
      return;
    }

    const androidSettings =
        AndroidInitializationSettings(_androidNotificationIcon);
    const darwinSettings = DarwinInitializationSettings();
    const initSettings = InitializationSettings(
      android: androidSettings,
      iOS: darwinSettings,
      macOS: darwinSettings,
    );

    _notifDebug('local notifications init start');
    await _flutterLocalNotificationsPlugin.initialize(
      initSettings,
      onDidReceiveNotificationResponse: _handleLocalNotificationResponse,
      onDidReceiveBackgroundNotificationResponse:
          _handleLocalNotificationResponse,
    );

    final androidPlugin =
        _flutterLocalNotificationsPlugin.resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();
    await androidPlugin?.createNotificationChannel(_basicNotificationChannel);
    _notifDebug(
        'android basic channel ensured id=${_basicNotificationChannel.id}');
    await androidPlugin?.createNotificationChannel(_bookingNotificationChannel);
    _notifDebug(
      'android booking channel ensured id=${_bookingNotificationChannel.id}',
    );

    _localNotificationsInitialized = true;
    _notifDebug('local notifications initialized');
  }

  static Future<void> _requestDevicePermissions() async {
    var permissionDialogShown = false;
    try {
      final settings = await FirebaseMessaging.instance.requestPermission(
        alert: true,
        badge: true,
        sound: true,
        provisional: false,
      );
      _notifDebug(
        'firebase permission status=${settings.authorizationStatus}',
      );
      bookingProbe(
        (p) => p.emit(
          TracePoint.permissionChecked,
          flag: settings.authorizationStatus == AuthorizationStatus.denied,
        ),
      );
      if (settings.authorizationStatus == AuthorizationStatus.denied &&
          !AuthService.inReviewMode()) {
        permissionDialogShown = true;
        showPermissionSettingsDialog(
          permissionName: "Notifications",
          reason: 'Please allow notifications in Settings so we can send '
              'booking updates and important alerts.',
        );
      }
    } catch (e) {
      _notifDebug('firebase permission request error=${e.runtimeType}');
    }

    try {
      final iosPlugin = _flutterLocalNotificationsPlugin
          .resolvePlatformSpecificImplementation<
              IOSFlutterLocalNotificationsPlugin>();
      await iosPlugin?.requestPermissions(
        alert: true,
        badge: true,
        sound: true,
      );
      _notifDebug('local iOS notification permissions requested');
    } catch (e) {
      _notifDebug('local iOS notification permissions error=${e.runtimeType}');
    }

    try {
      final macPlugin = _flutterLocalNotificationsPlugin
          .resolvePlatformSpecificImplementation<
              MacOSFlutterLocalNotificationsPlugin>();
      await macPlugin?.requestPermissions(
        alert: true,
        badge: true,
        sound: true,
      );
      _notifDebug('local macOS notification permissions requested');
    } catch (e) {
      _notifDebug('local macOS notification permissions error=${e.runtimeType}');
    }

    if (defaultTargetPlatform != TargetPlatform.android) {
      return;
    }

    try {
      final statusBefore = await Permission.notification.status;
      _notifDebug('android notification status before=$statusBefore');
      if (statusBefore.isDenied) {
        final statusAfter = await Permission.notification.request();
        _notifDebug('android notification status after=$statusAfter');
        if (!statusAfter.isGranted &&
            !permissionDialogShown &&
            !AuthService.inReviewMode()) {
          permissionDialogShown = true;
          showPermissionSettingsDialog(
            permissionName: "Notifications",
            reason: 'Please allow notifications in Settings so we can send '
                'booking updates and important alerts.',
          );
        }
      } else if (!permissionDialogShown &&
          statusBefore.isPermanentlyDenied &&
          !AuthService.inReviewMode()) {
        permissionDialogShown = true;
        showPermissionSettingsDialog(
          permissionName: "Notifications",
          reason: 'Please allow notifications in Settings so we can send '
              'booking updates and important alerts.',
        );
      }
    } catch (e) {
      _notifDebug('android notification permission error=${e.runtimeType}');
    }
  }

  static void _attachForegroundListener() {
    _notifDebug(
        'foreground listener attaching existing=${_messageSubscription != null}');
    _messageSubscription ??= FirebaseMessaging.onMessage.listen(
      (RemoteMessage message) async {
        _iosTrace('foreground.entry');
        bookingProbe((p) => p.notification(TracePoint.pushForeground, message));
        unawaited(HomeViewModel.recoverBookingChat(message.data));
        _notifDebug(
          'receive foreground messageId=${message.messageId} '
          'sentTime=${message.sentTime} ttl=${message.ttl} '
          'chat=${message.data['is_chat'] == '1'}',
        );
        await showLocalNotification(message);
      },
      onError: (Object error) {
        _notifDebug('foreground listener error=${error.runtimeType}');
      },
    );
  }

  static void _attachOpenListener() {
    _notifDebug(
        'open listener attaching existing=${_messageOpenedSubscription != null}');
    _messageOpenedSubscription ??= FirebaseMessaging.onMessageOpenedApp.listen(
      (RemoteMessage message) async {
        bookingProbe((p) => p.notification(TracePoint.pushOpened, message));
        await _handleOpenedRemoteMessage(
          message,
          source: 'on_message_opened_app',
        );
      },
      onError: (Object error) {
        _notifDebug('open listener error=${error.runtimeType}');
      },
    );
  }

  static Future<void> _handleInitialRemoteMessage() async {
    try {
      final message = await FirebaseMessaging.instance.getInitialMessage();
      if (message == null) {
        return;
      }
      bookingProbe((p) => p.notification(TracePoint.pushLaunch, message));
      await _handleOpenedRemoteMessage(
        message,
        source: 'initial_remote_message',
      );
    } catch (e) {
      _notifDebug('initial message handling failed error=${e.runtimeType}');
    }
  }

  static Future<void> _handleOpenedRemoteMessage(
    RemoteMessage message, {
    required String source,
  }) async {
    _notifDebug(
      'notification opened source=$source messageId=${message.messageId} '
      'sentTime=${message.sentTime} chat=${message.data['is_chat'] == '1'}',
    );
    await recordOpenedNotificationPayload(
      Map<String, dynamic>.from(message.data),
      source: source,
    );
  }

  static Future<void> _restorePendingOpenedNotificationPayload() async {
    await StorageService.getPrefs();
    final rawPayload = StorageService.prefs?.getString(
      _pendingOpenedNotificationPayloadStorageKey,
    );
    if (rawPayload == null || rawPayload.trim().isEmpty) {
      return;
    }
    try {
      final decoded = jsonDecode(rawPayload);
      if (decoded is Map) {
        setLatestOpenedNotificationPayload(
          Map<String, dynamic>.from(decoded),
        );
      }
    } catch (_) {
      await StorageService.prefs?.remove(
        _pendingOpenedNotificationPayloadStorageKey,
      );
      return;
    }
  }

  static Future<void> recordOpenedNotificationPayload(
    Map<String, dynamic> payload, {
    required String source,
  }) async {
    final normalizedPayload = Map<String, dynamic>.from(payload);
    normalizedPayload['__open_source'] = source;
    setLatestOpenedNotificationPayload(normalizedPayload);
    await StorageService.getPrefs();
    await StorageService.prefs?.setString(
      _pendingOpenedNotificationPayloadStorageKey,
      jsonEncode(normalizedPayload),
    );
  }

  static void _attachTokenRefreshListener() {
    _notifDebug(
      'token refresh listener attaching existing=${_tokenRefreshSubscription != null}',
    );
    _tokenRefreshSubscription ??=
        FirebaseMessaging.instance.onTokenRefresh.listen(
      (String token) async {
            bookingProbe(
              (p) => p.emit(TracePoint.tokenRefreshed, flag: token.isNotEmpty),
            );
        if (token.isEmpty) {
          _notifDebug('token refresh empty token');
          return;
        }
        _notifDebug('token refresh length=${token.length}');
        fcmToken = token;
        await syncTokenWithServer(forceSync: true);
      },
      onError: (Object error) {
        _notifDebug('token refresh listener error=${error.runtimeType}');
      },
    );
  }

  static Future<void> showLocalNotification(RemoteMessage message) async {
    _notifDebug(
      'create local notification start messageId=${message.messageId} '
      'sentTime=${message.sentTime} dataKeys=${message.data.keys.join(",")}',
    );
    String? key;
    Object? ticket;
    try {
      await _ensureLocalNotificationsInitialized();
      key = _notificationDedupeKey(message);
      ticket = _deliveryGuard.reserve(key);
      if (ticket == null) {
        _notifDebug('local notification skipped duplicate');
        _iosTrace('duplicateSkipped');
        return;
      }

      final title = _notificationTitleFromMessage(message);
      final body = _notificationBodyFromMessage(message);
      if (title == null && body == null) {
        _deliveryGuard.failed(key, ticket);
        _iosTrace('emptySkipped');
        _notifDebug(
          'local notification skipped empty title/body messageId=${message.messageId}',
        );
        return;
      }

      final channel = _isRideStatusUpdate(message)
          ? _bookingNotificationChannel
          : _basicNotificationChannel;
      _notifDebug(
        'create local notification details messageId=${message.messageId} '
        'channel=${channel.id} chat=${message.data['is_chat'] == '1'}',
      );

      final androidDetails = AndroidNotificationDetails(
        channel.id,
        channel.name,
        channelDescription: channel.description,
        importance: Importance.max,
        priority: Priority.high,
        playSound: true,
        enableLights: true,
        enableVibration: true,
        color: const Color(0xFF007BFF),
        icon: _androidNotificationIcon,
        sound: channel.sound,
        ticker: title,
        visibility: NotificationVisibility.public,
        category: AndroidNotificationCategory.message,
      );
      final darwinDetails = DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentBanner: true,
        presentList: true,
        presentSound: true,
        sound: channel.id == _bookingNotificationChannel.id
            ? _bookingDarwinNotificationSound
            : _basicDarwinNotificationSound,
      );
      _notifDebug(
        'create local notification platformDetails androidSound=${channel.sound} '
        'darwinSound=${channel.id == _bookingNotificationChannel.id ? _bookingDarwinNotificationSound : _basicDarwinNotificationSound}',
      );

      _iosTrace('showRequested');
      await _flutterLocalNotificationsPlugin.show(
        Random().nextInt(1000000),
        title,
        body,
        NotificationDetails(
          android: androidDetails,
          iOS: darwinDetails,
          macOS: darwinDetails,
        ),
        payload: jsonEncode(message.data),
      );
      _iosTrace('showReturned');
      _notifDebug('created local notification channel=${channel.id}');
    } catch (e) {
      if (key != null && ticket != null) _deliveryGuard.failed(key, ticket);
      _iosTrace('showFailed ${e.runtimeType}');
      _notifDebug('local notification failed error=${e.runtimeType}');
      // Foreground/background notification rendering is best-effort only.
    }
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
