import 'dart:convert';

import '../api/rezka/rezka_api.dart';
import '../player/player_storage.dart';
import 'config.dart';
import 'i18n.dart';
import 'session.dart' show kNotificationsKey;
import 'storage.dart';

/// What a backup file can carry (RN Type/Backup, same keys): picked one by one for an
/// export, and replacing what the device has on an import.
enum BackupSection {
  settingsAppearance('Appearance settings'),
  settingsNetwork('Network settings'),
  settingsDownloads('Downloads settings'),
  settingsPlayer('Player settings'),
  settingsOther('Other settings'),
  bookmarks('Local bookmarks'),
  watchHistory('Watch history'),
  comments('My comments'),
  notifications('Notifications'),
  playerTime('Playback progress');

  const BackupSection(this._titleKey);

  final String _titleKey;

  String get title => t(_titleKey);
  bool get isSettings => index <= settingsOther.index;
}

const String _localBookmarksKey = 'localBookmarks';
const String _localHistoryKey = 'localHistory';
const String _localCommentsKey = 'localComments';

const Set<String> _networkKeys = {'strictConnectionCheck', 'videosWithoutAccount'};
const Set<String> _playerKeys = {'hidePremiumVoices'};
const Set<String> _otherKeys = {'checkForUpdates', 'isFirestore'};

/// About this device and not about what the user likes: never part of a backup.
const Set<String> _deviceKeys = {'isTV', 'isConfigured', 'securedSettings', 'downloadsPath'};

/// Settings without a default, which there is no value to compare an imported one with.
const Map<String, BackupSection> _optionalKeys = {
  'themeScheme': BackupSection.settingsAppearance,
  'playerBufferTimeSetting': BackupSection.settingsPlayer,
  'playerSavedBrightness': BackupSection.settingsPlayer,
};

BackupSection? _sectionOf(String key) {
  if (_deviceKeys.contains(key)) return null;
  if (_optionalKeys[key] case final BackupSection section) return section;
  if (!DeviceConfig.defaults.containsKey(key)) return null;
  if (_networkKeys.contains(key)) return BackupSection.settingsNetwork;
  if (_otherKeys.contains(key)) return BackupSection.settingsOther;
  if (key.startsWith('downloads')) return BackupSection.settingsDownloads;
  if (key.startsWith('player') || _playerKeys.contains(key)) return BackupSection.settingsPlayer;
  return BackupSection.settingsAppearance;
}

/// The file is the user's own and lands in the storage everything reads, so a value of
/// another kind than the setting's is dropped.
bool _fits(String key, Object? value) {
  if (_optionalKeys.containsKey(key)) return key == 'themeScheme' ? value is String : value is num;
  return switch (DeviceConfig.defaults[key]) {
    bool() => value is bool,
    num() => value is num,
    String() => value is String,
    List() => value is List && value.every((v) => v is String),
    _ => false,
  };
}

/// The settings of one section out of a stored or imported config.
Map<String, Object?> sectionConfig(BackupSection section, Object? config) => {
      if (config is Map)
        for (final MapEntry<Object?, Object?> e in config.entries)
          if (e.key case final String key when _sectionOf(key) == section && _fits(key, e.value))
            key: e.value,
    };

/// [current] with the settings of the imported sections: what the file leaves out goes
/// back to its default, everything else stays.
Map<String, Object?> mergeConfig(Map<String, Object?> current, Map<BackupSection, Object?> imported) => {
      for (final MapEntry<String, Object?> e in current.entries)
        if (!imported.containsKey(_sectionOf(e.key))) e.key: e.value,
      for (final MapEntry<String, Object?> e in DeviceConfig.defaults.entries)
        if (imported.containsKey(_sectionOf(e.key))) e.key: e.value,
      for (final MapEntry<BackupSection, Object?> e in imported.entries) ...sectionConfig(e.key, e.value),
    };

const Set<String> _serviceTextKeys = {'provider', 'cdn', 'userAgentNew', 'officialMode', 'officialModeShareLink'};

Map<String, Object?> _serviceConfig(Object? raw) => {
      if (raw is Map)
        for (final MapEntry<Object?, Object?> e in raw.entries)
          if ((_serviceTextKeys.contains(e.key) && e.value is String) || (e.key == 'autoCdn' && e.value is bool))
            e.key! as String: e.value,
    };

/// Only categories that are whole, with the films there is a card for; null when it is no
/// bookmarks at all.
Map<String, Object?>? sanitizeBookmarks(Object? raw) {
  if (raw is! Map || raw['categories'] is! List || raw['films'] is! Map) return null;
  final Map<Object?, Object?> films = {
    for (final MapEntry<Object?, Object?> e in (raw['films'] as Map).entries)
      if (e.value case {'id': String _, 'link': String _, 'title': String _}) e.key: e.value,
  };
  return {
    'categories': [
      for (final Object? c in raw['categories'] as List)
        if (c case {'id': String _, 'title': String _, 'filmIds': final List<Object?> ids})
          {...(c as Map).cast<String, Object?>(), 'filmIds': ids.where(films.containsKey).toList()},
    ],
    'films': films,
  };
}

/// The history of the local mode, with the films there is a page to open for.
List<Object?>? _watchHistory(Object? raw) => raw is! List
    ? null
    : [
        for (final Object? item in raw)
          if (item case {'id': String _, 'link': String _, 'title': String _, 'updatedAt': num _}) item,
      ];

/// Where every film was stopped (see PlayerStorage), down to the positions that are whole.
List<Map<String, Object?>>? sanitizePlayerTime(Object? raw) {
  if (raw is! List) return null;
  bool isId(Object? value) => value == null || value is String;
  return [
    for (final Object? film in raw)
      if (film case {'filmId': final String id, 'voices': final Map<Object?, Object?> voices}
          when id.isNotEmpty)
        {
          'filmId': id,
          'lastVoiceId': isId(film['lastVoiceId']) ? film['lastVoiceId'] : null,
          'voices': {
            for (final MapEntry<Object?, Object?> voice in voices.entries)
              if (voice.value case {'timestamps': final Map<Object?, Object?> timestamps})
                voice.key: {
                  for (final String key in const ['lastSeasonId', 'lastEpisodeId'])
                    if (isId((voice.value! as Map)[key])) key: (voice.value! as Map)[key],
                  'timestamps': {
                    for (final MapEntry<Object?, Object?> entry in timestamps.entries)
                      if (entry.value case {'time': num _, 'progress': num _}) entry.key: entry.value,
                  },
                },
          },
        },
  ];
}

List<Object?>? _comments(Object? raw) => raw is! List
    ? null
    : [
        for (final Object? c in raw)
          if (c
              case {
                'id': String _,
                'filmId': String _,
                'link': String _,
                'title': String _,
                'text': String _,
                'createdAt': num _,
              })
            c,
      ];

List<Object?>? _notifications(Object? raw) => raw is! List
    ? null
    : [for (final Object? n in raw) if (n case {'name': String _, 'link': String _}) n];

/// A backup read from a file, down to what can be applied.
class Backup {
  const Backup._(this._data);

  static const String _app = 'lumen';
  static const int _version = 1;

  /// Null when it is not a backup of this app, or from a newer version of the format.
  static Backup? parse(String text) {
    final Object? json;
    try {
      json = jsonDecode(text);
    } on FormatException {
      return null;
    }
    if (json case {'app': _app, 'version': final num version, 'data': final Map<Object?, Object?> data}
        when version <= _version) {
      return Backup._({
        for (final BackupSection section in BackupSection.values)
          if (_read(section, data[section.name]) case final Object value) section: value,
      });
    }
    return null;
  }

  static Object? _read(BackupSection section, Object? raw) => switch (section) {
        BackupSection.bookmarks => sanitizeBookmarks(raw),
        BackupSection.watchHistory => _watchHistory(raw),
        BackupSection.playerTime => sanitizePlayerTime(raw),
        BackupSection.comments => _comments(raw),
        BackupSection.notifications => _notifications(raw),
        _ => raw is Map ? raw : null,
      };

  final Map<BackupSection, Object> _data;

  List<BackupSection> get sections => _data.keys.toList();
}

/// Writes and reads backups. The account (its login, cookies and profile) is never in one.
class BackupService {
  const BackupService({required this.storage, required this.api, required this.player});

  final AppStorage storage;
  final RezkaApi api;
  final PlayerStorage player;

  static String fileName(DateTime now) {
    String pad(int n) => '$n'.padLeft(2, '0');
    return 'lumen-backup-${now.year}-${pad(now.month)}-${pad(now.day)}-${pad(now.hour)}${pad(now.minute)}.json';
  }

  /// How many things a section holds; null for the settings.
  int? count(BackupSection section) => switch (_collect(section, const {})) {
        {'films': final Map<Object?, Object?> films} => films.length,
        final List<Object?> items => items.length,
        _ => null,
      };

  String export(Iterable<BackupSection> sections, {required String appVersion}) {
    final Map<String, Object?> config =
        DeviceConfig.fromStored(storage.config.loadMap(DeviceConfig.storageKey)).toJson();
    return const JsonEncoder.withIndent('  ').convert({
      'app': Backup._app,
      'version': Backup._version,
      'appVersion': appVersion,
      'createdAt': DateTime.now().millisecondsSinceEpoch,
      'data': {for (final BackupSection s in sections) s.name: _collect(s, config)},
    });
  }

  Object _collect(BackupSection section, Map<String, Object?> config) => switch (section) {
        BackupSection.bookmarks => sanitizeBookmarks(storage.localLibrary.load(_localBookmarksKey)) ??
            const {'categories': <Object?>[], 'films': <String, Object?>{}},
        BackupSection.watchHistory =>
          _watchHistory(storage.localLibrary.load(_localHistoryKey)) ?? const [],
        BackupSection.playerTime => sanitizePlayerTime(player.loadAll()) ?? const [],
        BackupSection.comments => _comments(storage.comments.load(_localCommentsKey)) ?? const [],
        BackupSection.notifications => _notifications(storage.misc.load(kNotificationsKey)) ?? const [],
        _ => {
            'config': sectionConfig(section, config),
            if (section == BackupSection.settingsNetwork) 'service': _serviceConfig(api.effectiveConfig),
            if (section == BackupSection.settingsAppearance) 'language': I18n.language,
            if (section == BackupSection.settingsPlayer) 'playerQuality': player.quality,
          },
      };

  /// Puts the file's sections in place of the device's. The screens have to be told: what
  /// they show was read before.
  Future<void> apply(Backup backup) async {
    final Map<BackupSection, Map<Object?, Object?>> settings = {
      for (final MapEntry<BackupSection, Object> e in backup._data.entries)
        if (e.key.isSettings) e.key: e.value as Map,
    };
    if (settings.isNotEmpty) {
      storage.config.save(
        DeviceConfig.storageKey,
        mergeConfig(
          storage.config.loadMap(DeviceConfig.storageKey) ?? const {},
          {for (final e in settings.entries) e.key: e.value['config']},
        ),
      );
    }
    final Map<String, Object?> service = _serviceConfig(settings[BackupSection.settingsNetwork]?['service']);
    if (service.isNotEmpty) {
      api.materializeProviderOverride();
      service.forEach(api.setConfig);
    }
    if (settings[BackupSection.settingsPlayer]?['playerQuality'] case final String quality
        when quality.isNotEmpty) {
      player.quality = quality;
    }
    if (settings[BackupSection.settingsAppearance]?['language'] case final String language) {
      await I18n.setLanguage(storage, language);
    }
    if (backup._data[BackupSection.bookmarks] case final Object bookmarks) {
      storage.localLibrary.save(_localBookmarksKey, bookmarks);
    }
    if (backup._data[BackupSection.watchHistory] case final Object history) {
      storage.localLibrary.save(_localHistoryKey, history);
    }
    if (backup._data[BackupSection.playerTime] case final List<Map<String, Object?>> saved) {
      player.replaceAll(saved);
    }
    if (backup._data[BackupSection.comments] case final Object comments) {
      storage.comments.save(_localCommentsKey, comments);
    }
    if (backup._data[BackupSection.notifications] case final Object notifications) {
      storage.misc.save(kNotificationsKey, notifications);
    }
  }
}
