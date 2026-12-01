/**
 * The cinemar.cc player (the one kinogo embeds) ships its playlist as an obfuscated
 * `file` field: `#2`, a two digit char code of the delimiter, then base64 cut into
 * chunks. Every chunk longer than 32 has its last digit `t` saying how it was shuffled:
 * the first `t` chars were moved to the end and `2t` chars of junk wrap the rest.
 *
 * Kept free of React Native imports so it can be unit tested under node.
 */

export interface CinemarTrack {
  title?: string;
  /** Always the placeholder `#` for a playable track - the url comes from `playlist/load` */
  file?: string;
  /** Opaque payload posted to `playlist/load` as is */
  data?: unknown;
  folder?: CinemarTrack[];
}

/** base64 to a UTF-8 string - `atob` alone would mangle the Cyrillic titles */
const decodeBase64Utf8 = (value: string): string => {
  const binary = atob(value);
  let escaped = '';

  for (let i = 0; i < binary.length; i++) {
    escaped += `%${binary.charCodeAt(i).toString(16).padStart(2, '0')}`;
  }

  return decodeURIComponent(escaped);
};

export const decodeCinemarFile = (raw: string): CinemarTrack[] => {
  if (!raw.startsWith('#2')) {
    throw new Error('Unexpected cinemar file format');
  }

  const body = raw.substring(2);
  const delimiter = String.fromCharCode(parseInt(body.substring(0, 2), 10));

  let value = body.substring(2).split(delimiter).map((chunk) => {
    const t = parseInt(chunk.slice(-1), 10);

    return chunk.length > 32
      ? chunk.substring(2 * t, chunk.length - t - 1) + chunk.substring(0, t)
      : chunk;
  }).join('');

  if (value.length % 4) {
    value += '='.repeat(4 - (value.length % 4));
  }

  const tree = JSON.parse(decodeBase64Utf8(value));

  if (!Array.isArray(tree)) {
    throw new Error('Unexpected cinemar playlist');
  }

  return tree;
};

/** The embed iframe of a kinogo page, if it has one */
export const findCinemarEmbed = (html: string): string | null => {
  const match = html.match(
    /(?:data-src|src)=["']((?:https?:)?\/\/cinemar\.[a-z]+\/embed\/[^"']+)["']/
  );

  if (!match) {
    return null;
  }

  const url = match[1].replaceAll('&amp;', '&');

  return url.startsWith('//') ? `https:${url}` : url;
};

/** The raw `file` field of an embed page */
export const findCinemarFile = (html: string): string | null => {
  const match = html.match(/["']?file["']?\s*:\s*["'](#2[^"']+)["']/);

  return match ? match[1].replaceAll('\\/', '/') : null;
};

export const stripTags = (value?: string): string => (value ?? '').replace(/<[^>]+>/g, '').trim();

/** The first number in a title like `Сезон 2` / `3 серия`, or the 1-based position */
export const numberFromTitle = (title: string | undefined, position: number): string => {
  const match = stripTags(title).match(/\d+/);

  return match ? String(Number(match[0])) : String(position + 1);
};

export interface CinemarVariant {
  url: string;
  quality: string;
}

/** The variants of an HLS master playlist, with urls resolved against it */
export const parseMasterPlaylist = (masterUrl: string, playlist: string): CinemarVariant[] => {
  const base = masterUrl.substring(0, masterUrl.split('?')[0].lastIndexOf('/') + 1);
  const lines = playlist.split(/\r?\n/).map((line) => line.trim());
  const variants: CinemarVariant[] = [];

  lines.forEach((line, idx) => {
    if (!line.startsWith('#EXT-X-STREAM-INF')) {
      return;
    }

    const uri = lines.slice(idx + 1).find((next) => next && !next.startsWith('#'));
    const height = line.match(/RESOLUTION=\d+x(\d+)/)?.[1];

    if (!uri || !height) {
      return;
    }

    variants.push({
      url: /^https?:\/\//.test(uri) ? uri : base + uri.replace(/^\.\//, ''),
      quality: `${height}p`,
    });
  });

  return variants;
};
