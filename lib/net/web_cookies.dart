import 'package:flutter/services.dart';

/// The WebView's cookie store (see WebCookiesChannel.kt).
abstract final class WebCookies {
  static const MethodChannel _channel = MethodChannel('lumen/web_cookies');

  static Future<String> getCookies(String url) async =>
      await _channel.invokeMethod<String>('getCookies', {'url': url}) ?? '';

  static Future<bool> clear() async => await _channel.invokeMethod<bool>('clearCookies') ?? false;

  static Future<String> defaultUserAgent() async =>
      await _channel.invokeMethod<String>('getDefaultUserAgent') ?? '';

  static Future<void> flush() => _channel.invokeMethod<void>('flush');
}
