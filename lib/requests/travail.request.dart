import 'dart:math';

import 'package:pwa/constants/api.dart';
import 'package:pwa/services/http.service.dart';
import 'package:pwa/services/storage.service.dart';

class TravailRequest extends HttpService {
  static const relayUrl = String.fromEnvironment('TRAVAIL_UAT_RELAY_URL');

  static bool get isConfigured => relayUrl.isNotEmpty;

  TravailRequest({String relay = relayUrl}) {
    final uri = Uri.tryParse(relay);
    if (uri == null ||
        !uri.hasAuthority ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        (uri.path.isNotEmpty && uri.path != '/') ||
        uri.hasQuery ||
        uri.hasFragment ||
        (uri.scheme != 'https' &&
            (uri.scheme != 'http' ||
                !const {'localhost', '127.0.0.1', '10.0.2.2'}
                    .contains(uri.host)))) {
      throw ArgumentError('Invalid Travail UAT relay origin');
    }
    host = uri.origin;
  }

  Future<Uri> createLaunchUrl() async {
    final response = await post(
      Api.travailLaunch,
      {'deviceId': await _deviceId()},
    ).timeout(const Duration(seconds: 15));
    final data = response.data;
    if (response.statusCode == 422 &&
        data is Map &&
        data['code'] == 'travail_profile_required') {
      throw const TravailProfileRequired();
    }

    final url = data is Map ? data['launchUrl'] : null;
    final uri = url is String ? Uri.tryParse(url) : null;
    if (response.statusCode != 200 ||
        uri == null ||
        uri.scheme != 'https' ||
        uri.authority != 'travail-uat.web.app' ||
        uri.path != '/' ||
        uri.queryParameters['sessionId']?.isNotEmpty != true) {
      throw StateError('Travail launch unavailable');
    }
    return uri;
  }

  Future<String> _deviceId() async {
    final prefs = await StorageService.getPrefs();
    const key = StorageService.travailDeviceIdKey;
    final existing = prefs.getString(key);
    if (existing != null) return existing;

    final random = Random.secure();
    final bytes = List.generate(16, (_) => random.nextInt(256));
    // Set the version and variant bits for a UUID v4.
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex =
        bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
    final id = [
      hex.substring(0, 8),
      hex.substring(8, 12),
      hex.substring(12, 16),
      hex.substring(16, 20),
      hex.substring(20),
    ].join('-');
    if (!await prefs.setString(key, id)) {
      await prefs.remove(key);
      throw StateError('Could not save the Travail device ID');
    }
    return id;
  }
}

class TravailProfileRequired implements Exception {
  const TravailProfileRequired();
}
