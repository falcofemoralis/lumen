import 'package:flutter/services.dart';

/// Thrown when the device has no speech recognizer to hand the search to.
class SpeechUnavailable implements Exception {
  const SpeechUnavailable();
}

/// Thrown when it listened and could not tell what was said, as without a connection.
class SpeechFailed implements Exception {
  const SpeechFailed();
}

const MethodChannel _channel = MethodChannel('lumen/speech');

/// Listens (see SpeechChannel.kt) and gives back what was said, or null when nothing was or
/// the user backed out. [onWords] gets what is heard so far.
///
/// Russian like the RN app: that is what the site's titles are in.
Future<String?> recognizeSpeech({
  String language = 'ru-RU',
  void Function(String words)? onWords,
}) async {
  _channel.setMethodCallHandler((call) async {
    if (call.method == 'words') onWords?.call(call.arguments as String);
  });
  try {
    final String? text = await _channel.invokeMethod<String>('recognize', {'language': language});
    final String? trimmed = text?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  } on PlatformException catch (error) {
    if (error.code == 'unavailable') throw const SpeechUnavailable();
    if (error.code == 'failed') throw const SpeechFailed();
    rethrow;
  }
}

/// Ends the listening: [recognizeSpeech] answers with what was said until now.
Future<void> stopSpeech() => _channel.invokeMethod<void>('stop');

/// Ends it with nothing.
Future<void> cancelSpeech() => _channel.invokeMethod<void>('cancel');
