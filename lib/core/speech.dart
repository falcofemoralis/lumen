import 'package:flutter/services.dart';

/// Thrown when the device has no speech recognizer to hand the search to.
class SpeechUnavailable implements Exception {
  const SpeechUnavailable();
}

const MethodChannel _channel = MethodChannel('lumen/speech');

/// Listens through the system's speech recognizer (its own UI, see SpeechChannel.kt) and
/// gives back what was said, or null when the user backed out.
///
/// Russian like the RN app: that is what the site's titles are in.
Future<String?> recognizeSpeech({String language = 'ru-RU'}) async {
  try {
    final String? text = await _channel.invokeMethod<String>('recognize', {'language': language});
    final String? trimmed = text?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  } on PlatformException catch (error) {
    if (error.code == 'unavailable') throw const SpeechUnavailable();
    rethrow;
  }
}
