import 'dart:convert';

import 'package:flutter/services.dart';

import 'storage.dart';

/// The translations in assets/i18n. Keys are the English strings: a new one goes into all
/// four files.
abstract final class I18n {
  static const List<String> languages = ['en', 'ru', 'uk', 'es'];

  /// Same default and storage key as the RN app had, whose settings are kept.
  static const String fallbackLanguage = 'ru';
  static const String storageKey = 'user-language';

  static String _language = fallbackLanguage;
  static Map<String, String> _strings = const {};
  static Map<String, String> _fallback = const {};

  static String get language => _language;

  /// Loads the stored language. Called once before the app starts.
  static Future<void> init(AppStorage storage) async {
    final String? stored = storage.config.loadString(storageKey);
    _fallback = await _loadStrings(fallbackLanguage);
    await _use(languages.contains(stored) ? stored! : fallbackLanguage);
  }

  /// Switches the language and remembers it. The app has to be rebuilt afterwards.
  static Future<void> setLanguage(AppStorage storage, String language) async {
    if (!languages.contains(language)) return;
    storage.config.saveString(storageKey, language);
    await _use(language);
  }

  static Future<void> _use(String language) async {
    _strings = language == fallbackLanguage ? _fallback : await _loadStrings(language);
    _language = language;
  }

  static Future<Map<String, String>> _loadStrings(String language) async {
    final String json = await rootBundle.loadString('assets/i18n/$language.json');
    return (jsonDecode(json) as Map<String, dynamic>).cast<String, String>();
  }

  static String translate(String key, Map<String, Object?> args) {
    String text = _strings[key] ?? _fallback[key] ?? key;
    if (args.isNotEmpty) {
      args.forEach((name, value) => text = text.replaceAll('{{$name}}', '$value'));
    }
    return text;
  }
}

/// Translates [key]; `{{name}}` placeholders are filled from [args].
String t(String key, [Map<String, Object?> args = const {}]) => I18n.translate(key, args);
