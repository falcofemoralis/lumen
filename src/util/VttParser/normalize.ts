/**
 * Storyboards that are not quite what the parser takes, made into ones it does.
 *
 * Kept free of React Native imports so it can be unit tested under node.
 */

const BARE_TIMESTAMP = /^\d+:\d{2}(?::\d{2})?$/;

/**
 * `node-webvtt` is strict where some players (cinemar) are not, and throws on the lot:
 * - a timing has to have a fraction (`00:00:20.000`), not a whole second (`00:00:20`)
 * - the signature has to be followed by a blank line
 * - cues have to be separated by blank lines, which is how it tells them apart
 */
export const normalizeVtt = (vtt: string): string => {
  const out: string[] = [];

  vtt.split(/\r?\n/).forEach((line, idx) => {
    // only when a cue follows straight away - header metadata (`Kind: ...`) stays put
    if (idx === 1 && line.includes('-->')) {
      out.push('');
    }

    if (!line.includes('-->')) {
      out.push(line);

      return;
    }

    const prev = out[out.length - 1];
    // a line right after a blank one is the cue's identifier, which belongs to it
    const prevIsIdentifier = out.length > 1 && out[out.length - 2].trim() === '';

    if (prev !== undefined && prev.trim() !== '' && !prevIsIdentifier) {
      out.push('');
    }

    out.push(
      line
        .split(' ')
        .map((token) => (BARE_TIMESTAMP.test(token) ? `${token}.000` : token))
        .join(' ')
    );
  });

  return out.join('\n');
};

/**
 * A cue naming its sprite sheet relative to the storyboard (`img1.jpg#xywh=...`),
 * resolved against the storyboard's own url so the image can be loaded on its own.
 */
export const resolveStoryboardPart = (part: string, storyboardUrl: string): string => {
  const value = part.trim();

  if (!value || /^[a-z][a-z0-9+.-]*:/i.test(value) || !/^https?:\/\//i.test(storyboardUrl)) {
    return value;
  }

  const origin = storyboardUrl.match(/^https?:\/\/[^/]+/i)?.[0] ?? '';

  if (value.startsWith('//')) {
    return `${storyboardUrl.split(':')[0]}:${value}`;
  }

  if (value.startsWith('/')) {
    return origin + value;
  }

  const path = storyboardUrl.split(/[?#]/)[0];

  return path.substring(0, path.lastIndexOf('/') + 1) + value.replace(/^\.\//, '');
};
