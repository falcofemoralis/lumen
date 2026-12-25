import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

import '../core/providers.dart';
import '../core/storage.dart';

/// The published version (RN UpdateInterface, update.example.json).
class AppUpdate {
  const AppUpdate({
    required this.version,
    required this.description,
    required this.url,
    required this.urls,
  });

  factory AppUpdate.fromJson(Map<String, Object?> json) => AppUpdate(
        version: json['versionName'] as String? ?? '',
        description: json['description'] as String? ?? '',
        url: json['downloadAndroidUrl'] as String? ?? '',
        urls: {
          if (json['downloadAndroidUrls'] case final Map<Object?, Object?> urls)
            for (final MapEntry<Object?, Object?> e in urls.entries)
              if (e.value case final String url when url.isNotEmpty) '${e.key}': url,
        },
      );

  final String version;
  final String description;

  /// The APK for every device, and the smaller ones by ABI.
  final String url;
  final Map<String, String> urls;

  /// [abis] are the device's, the best one first.
  String urlFor(List<String> abis) => abis.map((abi) => urls[abi]).nonNulls.firstOrNull ?? url;
}

/// "1.6.2" as a number to compare; anything but digits and dots is ignored.
int versionNumber(String version) {
  final List<int> parts = [
    for (final String part in version.replaceAll(RegExp(r'[^\d.]'), '').split('.')) int.tryParse(part) ?? 0,
    0,
    0,
  ];
  return parts[0] * 1000000 + parts[1] * 1000 + parts[2];
}

final Provider<AppUpdater> appUpdaterProvider = Provider<AppUpdater>(AppUpdater._);

/// Looks for a newer version and installs it (RN AppUpdater, Util/App).
class AppUpdater {
  AppUpdater._(this._ref);

  /// `--dart-define=UPDATE_URL=...` tests the updates with a file of one's own.
  static const String _testUrl = String.fromEnvironment('UPDATE_URL');
  static const String _url =
      'https://www.dropbox.com/scl/fi/gz7j11yaje0naix568od9/update.json?rlkey=7tfi07dvys885zvkqwiihpwlf&st=id57d5yf&dl=1';

  /// The published APKs are of this app. A build under another id (the Flutter app while
  /// it lives next to the RN one) would only install them beside itself.
  static const String _publishedId = 'com.falcofemoralis.lumen';

  /// Same misc key and shape as the RN app.
  static const String _cacheKey = 'app_update';
  static const Duration _cacheTtl = Duration(hours: 1);
  static const MethodChannel _channel = MethodChannel('lumen/install');

  final Ref _ref;
  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 30),
      // Between two pieces of it: a big file on a slow connection may take its time.
      receiveTimeout: const Duration(minutes: 1),
    ),
  );

  StoreBox get _misc => _ref.read(storageProvider).misc;

  /// The published version when it is newer than this one, else null.
  Future<({AppUpdate update, String current})?> check() async {
    final PackageInfo package = await PackageInfo.fromPlatform();
    if (_testUrl.isEmpty && package.packageName != _publishedId) return null;
    final AppUpdate update = await _published();
    return versionNumber(update.version) > versionNumber(package.version)
        ? (update: update, current: package.version)
        : null;
  }

  Future<AppUpdate> _published() async {
    final Map<String, Object?>? cached = _testUrl.isEmpty ? _misc.loadMap(_cacheKey) : null;
    if (cached case {'data': final Map<Object?, Object?> data, 'ttl': final num ttl}
        when DateTime.now().millisecondsSinceEpoch < ttl) {
      return AppUpdate.fromJson(data.cast());
    }
    final Response<String> response = await _dio.get<String>(
      _testUrl.isEmpty ? _url : _testUrl,
      options: Options(responseType: ResponseType.plain),
    );
    final Map<String, Object?> data = (jsonDecode(response.data ?? '') as Map).cast();
    _misc.save(_cacheKey, {
      'data': data,
      'ttl': DateTime.now().add(_cacheTtl).millisecondsSinceEpoch,
    });
    return AppUpdate.fromJson(data);
  }

  /// Whether the app may install packages; asks for it (the system's settings page) first.
  Future<bool> allowInstall() async => await _channel.invokeMethod<bool>('allow') ?? false;

  /// Where InstallChannel.kt can hand it out from (res/xml/apk_paths.xml).
  static Future<Directory> _folder() async =>
      Directory('${(await getApplicationSupportDirectory()).path}/updates');

  /// Downloads the APK for this device and opens the system's installer on it.
  /// [onProgress] gets a percentage.
  Future<void> install(
    AppUpdate update, {
    required void Function(int percent) onProgress,
    required CancelToken cancelToken,
  }) async {
    final String path = '${(await _folder()).path}/lumen.apk';
    await _dio.download(
      update.urlFor(_ref.read(deviceProvider).supportedAbis),
      path,
      cancelToken: cancelToken,
      onReceiveProgress: (received, total) {
        if (total > 0) onProgress(received * 100 ~/ total);
      },
    );
    if (cancelToken.isCancelled) return;
    await _channel.invokeMethod<void>('install', path);
  }

  /// Removes the APK of an earlier update. At the next start: the installer reads it for as
  /// long as the user takes to confirm.
  Future<void> cleanUp() async {
    try {
      final Directory folder = await _folder();
      if (await folder.exists()) await folder.delete(recursive: true);
    } on FileSystemException catch (_) {
      // Only takes up space; the next download replaces it.
    }
  }
}
