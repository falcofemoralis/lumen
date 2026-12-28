import 'package:device_info_plus/device_info_plus.dart';

/// Facts about the device, read once at startup.
class DeviceInfo {
  const DeviceInfo({
    required this.isTvHardware,
    required this.osVersion,
    required this.manufacturer,
    required this.model,
    required this.sdkInt,
    required this.supportedAbis,
  });

  /// The device reports Android TV (leanback / television) features. Only a default:
  /// the user picks TV or mobile mode in the app, like in the RN app.
  final bool isTvHardware;
  final String osVersion;
  final String manufacturer;
  final String model;
  final int sdkInt;
  final List<String> supportedAbis;

  static Future<DeviceInfo> load() async {
    final AndroidDeviceInfo info = await DeviceInfoPlugin().androidInfo;
    final List<String> features = info.systemFeatures;
    return DeviceInfo(
      isTvHardware: features.contains('android.software.leanback') ||
          features.contains('android.hardware.type.television'),
      osVersion: info.version.release,
      manufacturer: info.manufacturer,
      model: info.model,
      sdkInt: info.version.sdkInt,
      supportedAbis: info.supportedAbis,
    );
  }

  /// Same shape as the RN app's default user agent (expo-device values).
  String get defaultUserAgent =>
      'Mozilla/5.0 (Linux; Android $osVersion; $manufacturer $model) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/159.0.0.0 Safari/537.36';

  /// [stored] unless it is a default one of an earlier version of the app or of Android: any
  /// change of the network settings stored it along with them.
  String? customUserAgent(String? stored) {
    if (stored == null) return null;
    String shape(String agent) => agent.replaceAll(RegExp(r'(?<=Android |Chrome/)[\w.]+'), '');
    int chrome(String agent) =>
        int.tryParse(RegExp(r'(?<=Chrome/)\d+').firstMatch(agent)?.group(0) ?? '') ?? 0;
    final String current = defaultUserAgent;
    return shape(stored) == shape(current) && chrome(stored) <= chrome(current) ? null : stored;
  }
}
