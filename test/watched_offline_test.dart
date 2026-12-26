import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumen/api/providers.dart';
import 'package:lumen/api/rezka/rezka_api.dart';
import 'package:lumen/core/providers.dart';
import 'package:lumen/core/session.dart';
import 'package:lumen/net/http.dart';
import 'package:lumen/player/player_storage.dart';
import 'package:lumen/player/time_share.dart';
import 'package:lumen/player/watch_log.dart';

import 'fakes.dart';

class _Api implements RezkaApi {
  bool signedIn = true;
  Object? failure;

  /// Films whose watching the site refuses.
  final Set<String> refused = {};
  Completer<void>? gate;
  final List<String> told = [];

  @override
  bool get isSignedIn => signedIn;

  @override
  Future<void> saveWatch({
    required String filmId,
    required String voiceId,
    String? seasonId,
    String? episodeId,
  }) async {
    await gate?.future;
    if (failure case final Object failure) throw failure;
    if (refused.contains(filmId)) throw HttpException('500');
    told.add('$filmId/$voiceId/$seasonId/$episodeId');
  }

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late MemoryStorage storage;
  late _Api api;

  ProviderContainer open() {
    final container = ProviderContainer(overrides: [
      storageProvider.overrideWithValue(storage),
      deviceProvider.overrideWithValue(testDevice),
      apiProvider.overrideWithValue(api),
    ]);
    addTearDown(container.dispose);
    return container;
  }

  setUp(() {
    storage = MemoryStorage();
    api = _Api();
  });

  group('the site', () {
    test('is told right away with a connection', () async {
      final container = open();
      final WatchLog log = container.read(watchLogProvider);
      log.report(testFilm('1'), testVoice('56', '1', '2'));
      await log.flush();
      expect(api.told, ['1/56/1/2']);
      expect(log.isPending('1'), isFalse);
      expect(container.read(recentRevisionProvider), 1);
    });

    test('is told later without one, the last episode of each film in order', () async {
      api.failure = NetworkException('offline');
      final WatchLog log = open().read(watchLogProvider);
      log.report(testFilm('1'), testVoice('56', '1', '2'));
      log.report(testFilm('2'), testVoice('7', '3', '1'));
      log.report(testFilm('1'), testVoice('56', '1', '3'));
      await log.flush();
      expect(api.told, isEmpty);
      expect(log.isPending('1'), isTrue);

      // The app was closed in between.
      api.failure = null;
      final WatchLog next = open().read(watchLogProvider);
      await next.flush();
      expect(api.told, ['2/7/3/1', '1/56/1/3']);
      expect(next.isPending('1'), isFalse);
      await next.flush();
      expect(api.told, hasLength(2));
    });

    test('an episode started while another is being sent is not lost', () async {
      api.gate = Completer();
      final WatchLog log = open().read(watchLogProvider);
      log.report(testFilm('1'), testVoice('56', '1', '1'));
      await Future<void>.delayed(Duration.zero);
      log.report(testFilm('1'), testVoice('56', '1', '2'));
      api.gate!.complete();
      await log.flush();
      expect(api.told.last, '1/56/1/2');
      expect(log.isPending('1'), isFalse);
    });

    test('one it refuses does not hold up the others, and is given up on', () async {
      api.refused.add('1');
      final WatchLog log = open().read(watchLogProvider);
      log.report(testFilm('1'), testVoice('56', '1', '1'));
      log.report(testFilm('2'), testVoice('56', '1', '1'));
      await log.flush();
      expect(api.told, ['2/56/1/1']);
      expect(log.isPending('1'), isTrue);
      for (int i = 0; i < 5; i++) {
        await log.flush();
      }
      expect(log.isPending('1'), isFalse);
    });

    test('is told nothing without an account or in the local mode', () async {
      api.signedIn = false;
      final WatchLog log = open().read(watchLogProvider);
      log.report(testFilm('1'), testVoice('56', '1', '1'));
      expect(log.isPending('1'), isFalse);

      api.signedIn = true;
      // A file whose voice is not known.
      log.report(testFilm('1'), testVoice('', '1', '1'));
      expect(log.isPending('1'), isFalse);
    });
  });

  group('time share', () {
    late HttpServer server;
    Map<String, Object?>? document;
    int failures = 0;

    Map<String, Object?> saved() => jsonDecode(
          ((document!['fields']! as Map)['savedTime'] as Map)['stringValue'] as String,
        ) as Map<String, Object?>;

    setUp(() async {
      document = null;
      failures = 0;
      storage.config.save('deviceConfig', {'isFirestore': true});
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        final String body = await utf8.decodeStream(request);
        if (failures > 0) {
          failures--;
          request.response.statusCode = 503;
        } else if (request.method == 'PATCH') {
          document = jsonDecode(body) as Map<String, Object?>;
        } else if (document == null) {
          request.response.statusCode = 404;
        } else {
          request.response.write(jsonEncode(document));
        }
        await request.response.close();
      });
    });
    tearDown(() => server.close(force: true));

    TimeShare share() {
      final container = open();
      final Provider<TimeShare> provider = Provider((ref) =>
          TimeShare(ref, baseUrl: 'http://127.0.0.1:${server.port}', testUser: 'test'));
      return container.read(provider);
    }

    test('a position waits for the connection', () async {
      failures = 100;
      final TimeShare offline = share();
      expect(offline.isActive, isTrue);
      offline.push('1', testVoice('56', '1', '2'), 100, 10);
      offline.push('1', testVoice('56', '1', '3'), 50, 5);
      offline.push('1', testVoice('56', '1', '3'), 60, 6);
      await offline.flush();
      expect(document, isNull);

      failures = 0;
      await share().flush();
      final Map<String, Object?> voice = (saved()['voices']! as Map)['56'] as Map<String, Object?>;
      expect(voice['lastEpisodeId'], '3');
      expect(((voice['timestamps']! as Map)['1-3'] as Map)['time'], 60);
      expect(((voice['timestamps']! as Map)['1-2'] as Map)['time'], 100);
      expect(storage.misc.load(kPendingPositionsKey), isNull);
    });

    test('is not taken back by a position from before another device went on', () async {
      final DateTime now = DateTime.now();
      final Map<String, Object?> theirs = PlayerStorage.withPosition(null,
          filmId: '1', voice: testVoice('56', '1', '5'), time: 9, progress: 1, deviceId: 'other');
      document = {
        'fields': {
          'savedTime': {'stringValue': jsonEncode(theirs)},
          'updatedAt': {
            'stringValue': TimeShare.formatDate(now.subtract(const Duration(hours: 1))),
          },
        },
      };
      Map<String, Object?> position(Duration ago) => {
            'k': {
              'filmId': '1', 'voiceId': '56', 'seasonId': '1', 'episodeId': '2',
              'time': 100, 'progress': 10,
              'at': now.subtract(ago).millisecondsSinceEpoch,
            },
          };
      storage.misc.save(kPendingPositionsKey, position(const Duration(hours: 2)));
      await share().flush();
      expect(saved(), theirs);
      expect(storage.misc.load(kPendingPositionsKey), isNull);

      storage.misc.save(kPendingPositionsKey, position(const Duration(minutes: 30)));
      await share().flush();
      expect(((saved()['voices']! as Map)['56'] as Map)['lastEpisodeId'], '2');
    });

    test('a reset takes the film back to its start on every device', () async {
      final TimeShare phone = share();
      phone.push('1', testVoice('56', '1', '2'), 100, 10);
      await phone.flush();
      phone.reset('1', DateTime.now());
      phone.push('1', testVoice('56', '1', '1'), 7, 1);
      await phone.flush();
      final Map<String, Object?> shared = saved();
      expect((((shared['voices']! as Map)['56'] as Map)['timestamps'] as Map).keys, ['1-1']);

      // A device that still has the old positions.
      final Map<String, Object?> old = PlayerStorage.withPosition(null,
          filmId: '1', voice: testVoice('56', '1', '3'), time: 9, progress: 1, deviceId: 'tv');
      final Map<String, Object?> merged = PlayerStorage.merged(old, shared, deviceId: 'tv');
      expect((((merged['voices']! as Map)['56'] as Map)['timestamps'] as Map).keys, ['1-1']);
      // The same reset does not do it twice.
      final Map<String, Object?> later = PlayerStorage.withPosition(merged,
          filmId: '1', voice: testVoice('56', '1', '2'), time: 9, progress: 1, deviceId: 'tv');
      final Map<String, Object?> again = PlayerStorage.merged(later, shared, deviceId: 'tv');
      expect((((again['voices']! as Map)['56'] as Map)['timestamps'] as Map).keys, ['1-1', '1-2']);
    });

    test('a reset without a connection takes the waiting positions along', () async {
      failures = 100;
      final TimeShare offline = share();
      storage.misc.save(kPendingPositionsKey, {
        for (final String film in ['1', '2'])
          '$film|56|1-2': {'filmId': film, 'voiceId': '56', 'time': 100, 'progress': 10, 'at': 0},
      });
      offline.reset('1', DateTime.now());
      expect(storage.misc.loadMap(kPendingPositionsKey)!.keys, ['2|56|1-2', '1|reset']);
      expect(await offline.pull('1'), isFalse, reason: 'or the old ones would be back');
    });
  });

  test('dates of the shared positions', () {
    final DateTime date = DateTime(2026, 3, 9, 7, 5, 1);
    expect(TimeShare.formatDate(date), '09/03/2026 07:05:01');
    expect(TimeShare.parseDate('09/03/2026 07:05:01'), date);
    expect(TimeShare.parseDate(''), isNull);
  });

  test('a default user agent of an earlier version is replaced, one of the user is not', () {
    final String current = testDevice.defaultUserAgent;
    expect(current, contains('Chrome/159.0.0.0'));
    expect(testDevice.customUserAgent(current.replaceFirst('/159', '/152')), isNull);
    expect(
      testDevice.customUserAgent(current.replaceFirst('/159', '/152').replaceFirst('15;', '14;')),
      isNull,
    );
    const String own = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) Chrome/152.0.0.0';
    expect(testDevice.customUserAgent(own), own);
    final String newer = current.replaceFirst('/159', '/170');
    expect(testDevice.customUserAgent(newer), newer);
  });
}
