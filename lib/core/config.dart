import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'providers.dart';
import 'storage.dart';

/// The device settings blob. Stored like in the RN app (src/config, ConfigContext): one
/// JSON object under `deviceConfig` in the `config` storage, read over the defaults so
/// keys an older blob lacks still have a value. Unknown keys are kept as they are.
class DeviceConfig {
  const DeviceConfig._(this._values);

  factory DeviceConfig.fromStored(Map<String, Object?>? stored) =>
      DeviceConfig._({...defaults, ...?stored});

  static const String storageKey = 'deviceConfig';

  /// Defaults of the RN app's `defaultConfig`. What was added since is off, or as it was before,
  /// until the user turns it on; but for the pattern of the account page.
  static const Map<String, Object?> defaults = {
    'isConfigured': false,
    'isTV': false,
    'isFirestore': false,
    'securedSettings': false,
    'isLowMode': false,
    'isTVAwake': false,
    'numberOfColumnsMobile': 3,
    'numberOfColumnsTV': 6,
    'recentTwoColumnsTV': false,
    'hiddenCountries': <String>[],
    'initialRoute': 'Home',
    'playerRewindSeconds': 10,
    'playerBackwardRewindSeconds': 10,
    'playerShowBufferTime': false,
    'playerShowEndTime': false,
    'playerShowEpisodeName': false,
    'playerShowEpisodeDate': false,
    'playerSubtitlesCustomStyle': false,
    'playerSubtitlesSizeScale': 1,
    'playerSubtitlesColor': '#FFFFFF',
    'playerSubtitlesBackgroundColor': '#FF000000',
    'playerSubtitlesEdgeType': 'outline',
    'playerSubtitlesBottomOffset': 0.08,
    'playerDualSubtitles': false,
    'playerSecondSubtitlesArrangement': 'above',
    'playerSecondSubtitlesOffset': 0.02,
    'playerSecondSubtitlesSizeScale': 0.85,
    'playerSecondSubtitlesColor': '#FFFF00',
    'playerSecondSubtitlesBackgroundColor': '#00000000',
    'playerSecondSubtitlesEdgeType': 'outline',
    'playerStoryboard': true,
    'playerStoryboardAdjacentFrames': false,
    'downloadsSaveSubtitles': true,
    'downloadsSavePoster': true,
    'downloadsMaxParallel': 4,
    'playerSaveQuality': true,
    'playerAskQuality': false,
    'playerAutoNextEpisode': true,
    'playerKeepTimeOnVoiceChange': false,
    'playerAutoFrameRateEnabled': false,
    'playerAutoFrameRate': false,
    'playerVolumeNormalizationEnabled': false,
    'playerVolumeNormalization': false,
    'playerVolumeNormalizationStrength': 'medium',
    'playerLongPressSpeed': 1.5,
    'playerVolumeGesture': false,
    'playerBrightnessGesture': false,
    'playerSwapGestureSides': false,
    'playerGestureStep': 1,
    'playerSaveBrightness': false,
    'playerStopPlayOnButtonTV': false,
    'playerStopPlayShowInterfaceTV': true,
    'playerTrackKeysEpisodesTV': false,
    'playerBackBufferTimeSetting': 30,
    'sortVoicesByRating': false,
    'checkForUpdates': true,
    'strictConnectionCheck': true,
    'imagesFromMirror': false,
    'videosWithoutAccount': false,
    'playerDefaultAspectRatio': 'contain',
    'playerDefaultSpeed': 1,
    'isContinueBtnEnabled': false,
    'isResetProgressBtnEnabled': false,
    'isLocalLibrary': false,
    'commentPostingMobile': true,
    'commentPostingTV': false,
    'tvChannelsEnabled': true,
    'tvSearchEnabled': true,
    'showVotesCount': true,
    'showRecommendations': true,
    'showAgeRating': false,
    'accentColor': 'default',
    'accountPattern': true,
    'tabPosition': 'bottom',
    'mobileNavigationOrder': <String>[],
    'tvNavigationOrder': <String>[],
    'mobileNavigationHidden': <String>['Notifications', 'Downloads'],
    'tvNavigationHidden': <String>['Downloads'],
    'homeTabOrder': <String>[],
    'hidePremiumVoices': false,
    'playerPictureInPictureTV': false,
  };

  final Map<String, Object?> _values;

  Object? operator [](String key) => _values[key];

  bool flag(String key) => _values[key] == true;
  int integer(String key) => (_values[key] as num?)?.toInt() ?? 0;
  double number(String key) => (_values[key] as num?)?.toDouble() ?? 0;
  String? string(String key) => _values[key] as String?;
  List<String> strings(String key) =>
      (_values[key] as List?)?.whereType<String>().toList() ?? const [];

  bool get isConfigured => flag('isConfigured');
  bool get isTV => flag('isTV');
  bool get isLocalLibrary => flag('isLocalLibrary');
  int get numberOfColumnsTV => integer('numberOfColumnsTV');
  int get numberOfColumnsMobile => integer('numberOfColumnsMobile');
  bool get showVotesCount => flag('showVotesCount');
  bool get showRecommendations => flag('showRecommendations');
  bool get showAgeRating => flag('showAgeRating');

  /// Country names (lowercased) whose cards are hidden from listings.
  Set<String> get hiddenCountries =>
      strings('hiddenCountries').map((c) => c.toLowerCase()).toSet();

  DeviceConfig copyWith(String key, Object? value) => DeviceConfig._({..._values, key: value});

  Map<String, Object?> toJson() => _values;
}

class ConfigNotifier extends Notifier<DeviceConfig> {
  StoreBox get _box => ref.read(storageProvider).config;

  @override
  DeviceConfig build() {
    final DeviceConfig config = DeviceConfig.fromStored(_box.loadMap(DeviceConfig.storageKey));
    // Until the user picks a mode on the Welcome screen, follow the hardware.
    if (!config.isConfigured) {
      return config.copyWith('isTV', ref.read(deviceProvider).isTvHardware);
    }
    return config;
  }

  void set(String key, Object? value) {
    state = state.copyWith(key, value);
    _box.save(DeviceConfig.storageKey, state.toJson());
  }
}

final NotifierProvider<ConfigNotifier, DeviceConfig> configProvider =
    NotifierProvider<ConfigNotifier, DeviceConfig>(ConfigNotifier.new);

/// Just the TV flag, so widgets that only care about the mode don't rebuild on every
/// settings change.
final Provider<bool> isTvProvider = Provider<bool>(
  (ref) => ref.watch(configProvider.select((config) => config.isTV)),
);
