import 'dart:convert';

import 'package:mmkv/mmkv.dart';
import 'package:path_provider/path_provider.dart';

/// One MMKV instance holding JSON-encoded values, like the RN app's `StorageWrapper`
/// (src/util/Storage): objects are stored as JSON strings, plain strings as-is.
class StoreBox {
  StoreBox(this._mmkv);

  final MMKV _mmkv;

  String? loadString(String key) {
    try {
      return _mmkv.decodeString(key);
    } catch (_) {
      return null;
    }
  }

  bool saveString(String key, String value) {
    try {
      return _mmkv.encodeString(key, value);
    } catch (_) {
      return false;
    }
  }

  /// The JSON-decoded value; the raw string when it is not JSON (same fallback as RN).
  Object? load(String key) {
    final String? raw = loadString(key);
    if (raw == null) return null;
    try {
      return jsonDecode(raw);
    } catch (_) {
      return raw;
    }
  }

  /// [load] as a JSON object, or null when missing or not an object.
  Map<String, Object?>? loadMap(String key) {
    final Object? value = load(key);
    return value is Map ? value.cast<String, Object?>() : null;
  }

  bool save(String key, Object? value) {
    try {
      return saveString(key, jsonEncode(value));
    } catch (_) {
      return false;
    }
  }

  void remove(String key) {
    try {
      _mmkv.removeValue(key);
    } catch (_) {}
  }

  void clear() {
    try {
      _mmkv.clearAll();
    } catch (_) {}
  }

  List<String> get keys {
    try {
      return _mmkv.allKeys;
    } catch (_) {
      return const [];
    }
  }
}

/// All app storages. Instance ids, location and encoding match the RN app, so the
/// Flutter app reads the RN app's data (settings, login cookies, history...) when it
/// replaces it under the same package id.
class AppStorage {
  AppStorage._();

  /// react-native-mmkv keeps its files in `<filesDir>/mmkv`; MMKV for Flutter would
  /// default to `app_flutter/mmkv`. On Android, the support directory is `filesDir`.
  static Future<AppStorage> init() async {
    final support = await getApplicationSupportDirectory();
    await MMKV.initialize(rootDir: '${support.path}/mmkv', logLevel: MMKVLogLevel.Warning);
    return AppStorage._();
  }

  late final StoreBox config = StoreBox(MMKV('config'));
  late final StoreBox cookies = StoreBox(MMKV('cookies'));
  late final StoreBox secondaryCookies = StoreBox(MMKV('cookiesSecondary'));
  late final StoreBox player = StoreBox(MMKV('player'));
  late final StoreBox misc = StoreBox(MMKV('misc'));
  late final StoreBox downloads = StoreBox(MMKV('downloads'));
  late final StoreBox localLibrary = StoreBox(MMKV('localLibrary'));
  late final StoreBox comments = StoreBox(MMKV('comments'));
}
