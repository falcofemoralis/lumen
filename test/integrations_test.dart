import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:lumen/api/models.dart';
import 'package:lumen/api/rezka/rezka_api.dart';
import 'package:lumen/core/backup.dart';
import 'package:lumen/core/config.dart';
import 'package:lumen/integrations/app_update.dart';
import 'package:lumen/integrations/background.dart';
import 'package:lumen/integrations/deep_links.dart';
import 'package:lumen/integrations/tv_channels.dart';
import 'package:lumen/net/site_images.dart';

const String film = '/series/drama/91597-delo-dazhe-ne-v-izmene-2026.html';

FilmCard card(String id, {String link = film, String subtitle = '2023 - ..., США'}) => FilmCard(
      id: id,
      link: link,
      type: FilmType.series,
      poster: '',
      title: 'Film $id',
      subtitle: subtitle,
    );

class _NoApi implements RezkaApi {
  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('links: films from the app and the site', () {
    for (final String url in [
      filmDeepLink(film),
      filmDeepLink('https://rezka-ua.net$film'),
      'https://rezka.ag$film',
      'http://hdrezka.tv/$film?x=1',
    ]) {
      expect((parseDeepLink(url) as FilmDeepLink?)?.link, film, reason: url);
    }
    final FilmCard opened = (parseDeepLink('https://rezka.ag/films/1-avatar-2009.html')! as FilmDeepLink).card;
    expect(opened.id, '1');
    expect(opened.type, FilmType.film);
  });

  test('links: anything else opens nothing', () {
    for (final String url in [
      '',
      'lumen://home',
      'lumen://film/',
      'lumen://film/%E0%A4%A',
      filmDeepLink('/announce'),
      'https://rezka.ag/',
      'https://rezka.ag/help/bm90IGEgbGluaw/',
      'file:///films/1-avatar.html',
    ]) {
      expect(parseDeepLink(url), isNull, reason: url);
    }
    final String help = base64.encode(utf8.encode(Uri.encodeComponent('https://example.com/a')));
    expect((parseDeepLink('https://rezka.ag/help/$help/')! as BrowserDeepLink).url, 'https://example.com/a');
  });

  test('home screen cards and search rows', () {
    final SiteImages images = SiteImages(api: _NoApi(), isFromMirror: () => false);
    final List<Map<String, Object?>> programs =
        TvChannels.programsOf([card('1'), card('1'), card('2', link: ''), for (int i = 10; i < 99; i++) card('$i')], images);
    expect(programs.length, 50);
    expect(programs.map((p) => p['id']).toSet().length, 50);
    expect(programs.first['series'], true);
    expect(programs.first['poster'], isNull);

    final List<Map<String, Object?>> rows = searchRowsOf([card('1'), card('2', subtitle: 'США')], images);
    expect(rows.map((r) => r['year']), [2023, null]);
  });

  test('update: versions and the APK for the device', () {
    expect(versionNumber('1.10.0') > versionNumber('1.9.9'), true);
    expect(versionNumber('v2'), versionNumber('2.0.0'));
    expect(versionNumber(''), 0);
    final AppUpdate update = AppUpdate.fromJson({
      'versionName': '2.0.0',
      'downloadAndroidUrl': 'all',
      'downloadAndroidUrls': {'armeabi-v7a': 'v7', 'arm64-v8a': 'v8', 'x86': ''},
    });
    expect(update.urlFor(['arm64-v8a', 'armeabi-v7a']), 'v8');
    expect(update.urlFor(['armeabi-v7a']), 'v7');
    expect(update.urlFor(['x86']), 'all');
  });

  test('backup: imported settings replace only their own section', () {
    final Map<String, Object?> merged = mergeConfig(
      {
        ...DeviceConfig.defaults,
        'isTV': true,
        'isConfigured': true,
        'numberOfColumnsTV': 8,
        'playerRewindSeconds': 30,
        'playerBufferTimeSetting': 60,
        'unknown': 1,
      },
      {
        BackupSection.settingsPlayer: {
          'playerBackwardRewindSeconds': 20,
          'playerSaveQuality': 'yes', // wrong type
          'numberOfColumnsTV': 2, // of another section
          'isTV': false, // of the device
        },
      },
    );
    expect(merged['playerBackwardRewindSeconds'], 20);
    expect(merged['playerRewindSeconds'], 10, reason: 'left out: back to the default');
    expect(merged.containsKey('playerBufferTimeSetting'), false);
    expect(merged['playerSaveQuality'], true);
    expect(merged['numberOfColumnsTV'], 8);
    expect(merged['isTV'], true);
    expect(merged['isConfigured'], true);
    expect(merged['unknown'], 1);
  });

  test('backup: every setting belongs to a section, except the device ones', () {
    final Set<String> covered = {
      for (final BackupSection s in BackupSection.values)
        if (s.isSettings) ...sectionConfig(s, DeviceConfig.defaults).keys,
    };
    expect(DeviceConfig.defaults.keys.toSet().difference(covered), {'isTV', 'isConfigured', 'securedSettings'});
  });

  test('backup: files of the RN app, and others', () {
    final Backup? backup = Backup.parse(jsonEncode({
      'app': 'lumen',
      'version': 1,
      'createdAt': 1,
      'data': {
        'settingsPlayer': {'config': {}},
        'bookmarks': {'categories': [], 'films': {}},
        'comments': 'broken',
      },
    }));
    expect(backup?.sections, [BackupSection.settingsPlayer, BackupSection.bookmarks]);
    expect(Backup.parse('{"app":"lumen","version":2,"data":{}}'), isNull);
    expect(Backup.parse('{"app":"other","version":1,"data":{}}'), isNull);
    expect(Backup.parse('not json'), isNull);

    expect(
      sanitizeBookmarks({
        'categories': [
          {'id': 'a', 'title': 'A', 'filmIds': ['1', '2'], 'createdAt': 5},
          {'id': 'b'},
        ],
        'films': {'1': {'id': '1', 'link': 'l', 'title': 't'}, '2': {'id': '2'}},
      }),
      {
        'categories': [
          {'id': 'a', 'title': 'A', 'filmIds': ['1'], 'createdAt': 5},
        ],
        'films': {'1': {'id': '1', 'link': 'l', 'title': 't'}},
      },
    );
  });
}
