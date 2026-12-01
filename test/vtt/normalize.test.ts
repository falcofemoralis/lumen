import assert from 'node:assert/strict';
import { test } from 'node:test';

import { normalizeVtt, resolveStoryboardPart } from 'Util/VttParser/normalize';

const storyboardUrl = 'https://cinemar.cc/static/preview/741/99741/abc/collection.vtt';

test('adds the fraction the parser wants to whole second timings', () => {
  const vtt = 'WEBVTT\n00:00:00 --> 00:00:20\nimg1.jpg#xywh=0,0,160,90\n\n00:20.5 --> 01:00:40.000 align:start\nx';

  assert.equal(
    normalizeVtt(vtt),
    'WEBVTT\n\n00:00:00.000 --> 00:00:20.000\nimg1.jpg#xywh=0,0,160,90\n\n00:20.5 --> 01:00:40.000 align:start\nx'
  );
});

test('separates cues written back to back, identifiers kept with their cue', () => {
  const vtt = 'WEBVTT\n00:00:00 --> 00:00:20\na.jpg\n00:00:20 --> 00:00:40\nb.jpg\n\nid3\n00:00:40.000 --> 00:01:00.000\nc.jpg';

  assert.equal(
    normalizeVtt(vtt),
    'WEBVTT\n\n00:00:00.000 --> 00:00:20.000\na.jpg\n\n00:00:20.000 --> 00:00:40.000\nb.jpg\n\nid3\n00:00:40.000 --> 00:01:00.000\nc.jpg'
  );
});

test('leaves the cue text alone', () => {
  assert.equal(normalizeVtt('WEBVTT\n\n12:30\n'), 'WEBVTT\n\n12:30\n');
});

test('resolves sprite sheets against the storyboard', () => {
  assert.equal(
    resolveStoryboardPart('img1.jpg#xywh=0,0,160,90', storyboardUrl),
    'https://cinemar.cc/static/preview/741/99741/abc/img1.jpg#xywh=0,0,160,90'
  );
  assert.equal(
    resolveStoryboardPart('/thumbs/1.jpg#xywh=0,0,1,1', storyboardUrl),
    'https://cinemar.cc/thumbs/1.jpg#xywh=0,0,1,1'
  );
  assert.equal(resolveStoryboardPart('//cdn.example/1.jpg', storyboardUrl), 'https://cdn.example/1.jpg');
});

test('keeps absolute and offline parts as they are', () => {
  assert.equal(resolveStoryboardPart(' https://x.example/1.jpg#xywh=0,0,1,1 ', storyboardUrl), 'https://x.example/1.jpg#xywh=0,0,1,1');
  assert.equal(resolveStoryboardPart('img1.jpg', '/data/user/0/storyboard.vtt'), 'img1.jpg');
});
