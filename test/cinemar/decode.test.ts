import assert from 'node:assert/strict';
import { test } from 'node:test';

import {
  decodeCinemarFile,
  findCinemarEmbed,
  findCinemarFile,
  numberFromTitle,
  parseMasterPlaylist,
} from 'Api/Cinemar/decode';

/** The inverse of the player's shuffle, for building fixtures */
const encode = (value: unknown, t = 3): string => {
  const base64 = Buffer.from(JSON.stringify(value), 'utf8').toString('base64').replace(/=+$/, '');
  const delimiter = '!';
  const chunks: string[] = [];

  for (let i = 0; i < base64.length; i += 40) {
    const orig = base64.substring(i, i + 40);
    const junk = 'x'.repeat(t);

    chunks.push(orig.length + 2 * t + 1 > 32
      ? orig.slice(-t) + junk + orig.slice(0, -t) + junk + t
      : orig);
  }

  return `#2${delimiter.charCodeAt(0)}${chunks.join(delimiter)}`;
};

const tree = [
  {
    title: 'Сезон 1',
    folder: [
      {
        title: 'Серия 1',
        folder: [
          { title: 'Дубляж', file: '#', data: 'aaa' },
          { title: '<b>Baibako</b>', file: '#', data: 'bbb' },
        ],
      },
    ],
  },
];

test('decodes the shuffled playlist, Cyrillic included', () => {
  assert.deepEqual(decodeCinemarFile(encode(tree)), tree);
  assert.deepEqual(decodeCinemarFile(encode(tree, 1)), tree);
});

test('rejects an unknown format', () => {
  assert.throws(() => decodeCinemarFile('[{"title":"x"}]'));
});

test('finds the embed and its file field', () => {
  assert.equal(
    findCinemarEmbed('<iframe data-src="//cinemar.cc/embed/99741/abc?x=1&amp;y=2" allowfullscreen>'),
    'https://cinemar.cc/embed/99741/abc?x=1&y=2'
  );
  assert.equal(findCinemarEmbed('<iframe src="https://example.com/embed/1">'), null);
  assert.equal(findCinemarFile('new Playerjs({id:"p", "file":"#2124abc|def"});'), '#2124abc|def');
});

test('numbers seasons and episodes from their titles', () => {
  assert.equal(numberFromTitle('Сезон 2', 0), '2');
  assert.equal(numberFromTitle('<span>03 серия</span>', 0), '3');
  assert.equal(numberFromTitle('Финал', 4), '5');
});

test('resolves the variants of a master playlist', () => {
  const master = 'https://cdn.example/a/b/hls.m3u8';
  const playlist = [
    '#EXTM3U',
    '#EXT-X-STREAM-INF:PROGRAM-ID=1,BANDWIDTH=352000,RESOLUTION=426x240',
    './240.mp4:hls:manifest.m3u8',
    '#EXT-X-STREAM-INF:PROGRAM-ID=1,BANDWIDTH=5192000,RESOLUTION=1920x1080',
    './1080.mp4:hls:manifest.m3u8',
  ].join('\n');

  assert.deepEqual(parseMasterPlaylist(master, playlist), [
    { url: 'https://cdn.example/a/b/240.mp4:hls:manifest.m3u8', quality: '240p' },
    { url: 'https://cdn.example/a/b/1080.mp4:hls:manifest.m3u8', quality: '1080p' },
  ]);
});
