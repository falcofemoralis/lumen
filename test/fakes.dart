import 'dart:convert';

import 'package:lumen/api/models.dart';
import 'package:lumen/core/device.dart';
import 'package:lumen/core/storage.dart';

/// Values are encoded like the real ones, so that only what survives that is stored.
class MemoryBox implements StoreBox {
  final Map<String, String> values = {};

  @override
  String? loadString(String key) => values[key];

  @override
  bool saveString(String key, String value) {
    values[key] = value;
    return true;
  }

  @override
  Object? load(String key) {
    final String? raw = values[key];
    if (raw == null) return null;
    try {
      return jsonDecode(raw);
    } on FormatException {
      return raw;
    }
  }

  @override
  Map<String, Object?>? loadMap(String key) {
    final Object? value = load(key);
    return value is Map ? value.cast<String, Object?>() : null;
  }

  @override
  bool save(String key, Object? value) => saveString(key, jsonEncode(value));

  @override
  void remove(String key) => values.remove(key);

  @override
  void clear() => values.clear();

  @override
  List<String> get keys => [...values.keys];
}

class MemoryStorage implements AppStorage {
  @override
  final StoreBox config = MemoryBox();
  @override
  final StoreBox cookies = MemoryBox();
  @override
  final StoreBox secondaryCookies = MemoryBox();
  @override
  final StoreBox player = MemoryBox();
  @override
  final StoreBox misc = MemoryBox();
  @override
  final StoreBox downloads = MemoryBox();
  @override
  final StoreBox localLibrary = MemoryBox();
  @override
  final StoreBox comments = MemoryBox();
}

const DeviceInfo testDevice = DeviceInfo(
  isTvHardware: false,
  osVersion: '15',
  manufacturer: 'Google',
  model: 'Pixel',
  sdkInt: 35,
  supportedAbis: [],
);

FilmVoice testVoice(String id, [String? season, String? episode]) => FilmVoice(
      id: id,
      identifier: id,
      title: 'Voice $id',
      isCamrip: '0',
      isDirector: '0',
      isAds: '0',
      isPremium: false,
      isActive: false,
      lastSeasonId: season,
      lastEpisodeId: episode,
    );

Film testFilm(String id, {List<FilmVoice> voices = const [], String poster = ''}) => Film(
      id: id,
      link: '/series/$id-film.html',
      type: FilmType.series,
      title: 'Film $id',
      poster: poster,
      voices: voices,
      hasVoices: voices.length > 1,
      hasSeasons: true,
    );
