import 'dart:convert';

/// Decrypts the provider's obfuscated stream list (port of RezkaApi/decode.ts).
///
/// The payload is base64 with "trash" inserted after `//_//` separators: base64 of
/// 2-3 symbol combinations of `@#!^$`. Every separator is tried, keeping the shortest
/// result, until none is left.
String decryptStreams(String encrypted) {
  if (!encrypted.startsWith('#')) return encrypted;

  const String separator = '//_//';
  const List<String> trashSymbols = ['@', '#', '!', '^', r'$'];
  const Set<String> clearBefore = {'/', '='};

  final RegExp trash = RegExp(
    [2, 3]
        .expand((n) => _cartesian(trashSymbols, n))
        .map((combo) => RegExp.escape(base64.encode(latin1.encode(combo))))
        .join('|'),
  );
  final Map<String, String> cache = {};

  String decrypt(String input) {
    final String? cached = cache[input];
    if (cached != null) return cached;

    final List<int> indexes = [];
    for (int i = input.indexOf(separator); i != -1; i = input.indexOf(separator, i + 1)) {
      indexes.add(i);
    }
    if (indexes.isEmpty) return cache[input] = input;

    String shortest = input;
    for (final int index in indexes) {
      final String rest = input.substring(index + separator.length);
      int cut = -1;
      for (int i = 0; i < rest.length; i++) {
        if (clearBefore.contains(rest[i])) {
          cut = i;
          break;
        }
      }
      final String before = cut == -1 ? rest : rest.substring(0, cut + 1);
      final String after = cut == -1 ? '' : rest.substring(cut + 1);
      final String candidate =
          decrypt(input.substring(0, index) + before.replaceAll(trash, '') + after);
      if (candidate.length < shortest.length) shortest = candidate;
    }
    return cache[input] = shortest;
  }

  return utf8.decode(base64.decode(base64.normalize(decrypt(encrypted.substring(2)))),
      allowMalformed: true);
}

Iterable<String> _cartesian(List<String> symbols, int n) => n > 1
    ? _cartesian(symbols, n - 1).expand((first) => symbols.map((second) => first + second))
    : symbols;
