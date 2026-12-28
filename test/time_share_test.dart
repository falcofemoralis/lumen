import 'package:flutter_test/flutter_test.dart';
import 'package:lumen/api/models.dart';
import 'package:lumen/player/player_storage.dart';

const String _tv = 'tv';
const String _phone = 'phone';

FilmVoice _voice(String id, [String? season, String? episode]) =>
    FilmVoice(id: id, identifier: id, title: id, isCamrip: '0', isDirector: '0',
            isAds: '0', isPremium: false, isActive: false)
        .copyWith(lastSeasonId: season, lastEpisodeId: episode);

Map<String, Object?> _save(
  Map<String, Object?>? previous,
  FilmVoice voice,
  double time,
  String deviceId,
) =>
    PlayerStorage.withPosition(previous,
        filmId: '1', voice: voice, time: time, progress: 10, deviceId: deviceId);

Object? _time(Map<String, Object?> saved, String voice, String key) =>
    (((saved['voices'] as Map)[voice] as Map)['timestamps'] as Map)[key]['time'];

void main() {
  test('another device\'s position replaces ours, our own shared one does not', () {
    final Map<String, Object?> local = _save(null, _voice('5'), 100, _tv);
    final Map<String, Object?> merged =
        PlayerStorage.merged(local, _save(null, _voice('5'), 40, _phone), deviceId: _tv);
    expect(_time(merged, '5', '0'), 40);

    // The last save did not get through: the local one is newer.
    final Map<String, Object?> kept =
        PlayerStorage.merged(local, _save(null, _voice('5'), 70, _tv), deviceId: _tv);
    expect(_time(kept, '5', '0'), 100);
  });

  test('a position taken over once follows the other device', () {
    final Map<String, Object?> first =
        PlayerStorage.merged(null, _save(null, _voice('5'), 40, _phone), deviceId: _tv);
    final Map<String, Object?> second =
        PlayerStorage.merged(first, _save(null, _voice('5'), 90, _phone), deviceId: _tv);
    expect(_time(second, '5', '0'), 90);
  });

  test('episodes and voices of both devices are kept, the last watched is the newest', () {
    Map<String, Object?> local = _save(null, _voice('5', '1', '1'), 100, _tv);
    local = _save(local, _voice('7', '1', '1'), 11, _tv);
    // What the other device adds to the shared copy of the first one.
    Map<String, Object?> shared = _save(null, _voice('5', '1', '1'), 100, _tv);
    shared = _save(shared, _voice('5', '1', '2'), 300, _phone);

    final Map<String, Object?> merged = PlayerStorage.merged(local, shared, deviceId: _tv);
    expect(_time(merged, '5', '1-1'), 100);
    expect(_time(merged, '5', '1-2'), 300);
    expect(_time(merged, '7', '1-1'), 11);
    expect(merged['lastVoiceId'], '5');
    expect((merged['voices'] as Map)['5']['lastEpisodeId'], '2');
  });

  test('odd shared data is survived', () {
    final Map<String, Object?> local = _save(null, _voice('5'), 100, _tv);
    for (final Map<String, Object?> odd in [
      {},
      {'voices': null},
      {'voices': {'5': null, '6': {'timestamps': {'0': null}}}, 'lastVoiceId': '6'},
    ]) {
      final Map<String, Object?> merged = PlayerStorage.merged(local, odd, deviceId: _tv);
      expect(_time(merged, '5', '0'), 100);
      expect(merged['lastVoiceId'], '5');
    }
  });
}
