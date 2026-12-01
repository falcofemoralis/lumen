import { FilmInterface } from 'Type/Film.interface';
import { FilmStreamInterface } from 'Type/FilmStream.interface';
import { FilmVideoInterface } from 'Type/FilmVideo.interface';
import { FilmVoiceInterface, SeasonInterface } from 'Type/FilmVoice.interface';
import { getClearanceUserAgent } from 'Util/Cloudflare';
import { customFetch } from 'Util/Fetch';

import {
  CinemarTrack,
  decodeCinemarFile,
  findCinemarEmbed,
  findCinemarFile,
  numberFromTitle,
  parseMasterPlaylist,
  stripTags,
} from './decode';

/**
 * Voices the provider does not have, borrowed from the cinemar player of a kinogo page.
 *
 * The kinogo page sits behind Cloudflare and is passed the way every other request is
 * (`customFetch` raises the WebView solver). The embed it points to carries a short
 * lived token, so it is looked up again for each session rather than stored.
 */
interface ExternalSource {
  /** Matched against the provider's film link, mirror independent */
  linkIncludes: string;
  /** The same page on kinogo's mirrors, tried in order */
  kinogoUrls: string[];
  voices: {
    id: string;
    title: string;
    /** Matched against the track titles of the cinemar playlist */
    match: RegExp;
  }[];
}

const SOURCES: ExternalSource[] = [
  {
    linkIncludes: '/11320-prostranstvo-2015',
    kinogoUrls: [
      'https://kinogo.mu/8793--prostranstvo-1.html',
      'https://user.kinogo.mu/8793--prostranstvo-1.html',
      'https://kinogo.ec/8793--prostranstvo-1.html',
    ],
    voices: [
      {
        id: 'cinemar-baibako',
        title: 'Baibako',
        match: /baibako|байбако/i,
      },
    ],
  },
];

const VOICE_ID_PREFIX = 'cinemar-';

/** How long a decoded playlist is reused before the embed is looked up again */
const TREE_TTL_MS = 30 * 60 * 1000;

const FALLBACK_USER_AGENT =
  'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/152.0.0.0 Safari/537.36';

interface LoadedTree {
  embedUrl: string;
  tree: CinemarTrack[];
  loadedAt: number;
}

const trees = new Map<string, Promise<LoadedTree>>();

let userAgent = FALLBACK_USER_AGENT;

/** The user agent the requests go out with - the provider's, so a solved clearance matches */
export const setCinemarUserAgent = (value: string) => {
  userAgent = value || FALLBACK_USER_AGENT;
};

const headersFor = (url: string, extra: Record<string, string> = {}) => ({
  'User-Agent': getClearanceUserAgent(new URL(url).hostname) ?? userAgent,
  ...extra,
});

const findSource = (film: FilmInterface) => SOURCES.find(
  ({ linkIncludes }) => film.link.includes(linkIncludes)
);

const findVoiceConfig = (film: FilmInterface, voice: FilmVoiceInterface) => {
  const source = findSource(film);
  const config = source?.voices.find(({ id }) => id === voice.id);

  if (!source || !config) {
    throw new Error(`No external source for the voice ${voice.title}`);
  }

  return { source, config };
};

export const isExternalVoice = (voice: FilmVoiceInterface) => voice.id.startsWith(VOICE_ID_PREFIX);

/** The borrowed voices for a film, to be appended to the ones the provider lists */
export const getExternalVoices = (film: FilmInterface): FilmVoiceInterface[] => {
  const source = findSource(film);

  if (!source) {
    return [];
  }

  return source.voices
    .filter(({ title }) => !film.voices.some((voice) => stripTags(voice.title).toLowerCase() === title.toLowerCase()))
    .map(({ id, title }) => ({
      id,
      identifier: '',
      title: `${title} (kinogo)`,
      isCamrip: '0',
      isDirector: '0',
      isAds: '0',
      isPremium: false,
      isActive: false,
    }));
};

const fetchText = async (url: string, headers: Record<string, string>) => {
  const res = await customFetch(url, { method: 'GET', headers });

  if (!res.ok) {
    throw new Error(`${new URL(url).hostname} answered ${res.status}`);
  }

  return res.text();
};

const loadTree = async (source: ExternalSource): Promise<LoadedTree> => {
  let lastError: unknown = new Error('kinogo page has no cinemar player');

  for (const pageUrl of source.kinogoUrls) {
    try {
      const page = await fetchText(pageUrl, headersFor(pageUrl));
      const embedUrl = findCinemarEmbed(page);

      if (!embedUrl) {
        lastError = new Error(`No cinemar player on ${pageUrl}`);
        continue;
      }

      const embed = await fetchText(embedUrl, headersFor(embedUrl, { Referer: pageUrl }));
      const file = findCinemarFile(embed);

      if (!file) {
        throw new Error('cinemar returned no playlist');
      }

      return {
        embedUrl,
        tree: decodeCinemarFile(file),
        loadedAt: Date.now(),
      };
    } catch (error) {
      lastError = error;
    }
  }

  throw lastError;
};

const getTree = async (source: ExternalSource, forceReload = false): Promise<LoadedTree> => {
  const key = source.linkIncludes;
  const cached = trees.get(key);

  if (cached && !forceReload) {
    try {
      const loaded = await cached;

      if (Date.now() - loaded.loadedAt < TREE_TTL_MS) {
        return loaded;
      }
    } catch {
      // a failed load is retried below
    }
  }

  const pending = loadTree(source);

  trees.set(key, pending);
  pending.catch(() => trees.delete(key));

  return pending;
};

const matchTrack = (tracks: CinemarTrack[] | undefined, match: RegExp) => (
  tracks?.find((track) => track.data !== undefined && match.test(stripTags(track.title)))
);

/** Series: `seasons -> episodes -> voice tracks` */
const findEpisodeTrack = (tree: CinemarTrack[], match: RegExp, seasonId: string, episodeId: string) => {
  const season = tree.find((s, idx) => numberFromTitle(s.title, idx) === seasonId);
  const episode = season?.folder?.find((e, idx) => numberFromTitle(e.title, idx) === episodeId);

  return matchTrack(episode?.folder, match);
};

export const getExternalSeasons = async (
  film: FilmInterface,
  voice: FilmVoiceInterface
): Promise<FilmVoiceInterface> => {
  const { source, config } = findVoiceConfig(film, voice);
  const { tree } = await getTree(source);

  const seasons: SeasonInterface[] = tree
    .map((season, sIdx) => ({
      name: stripTags(season.title) || `Сезон ${sIdx + 1}`,
      seasonId: numberFromTitle(season.title, sIdx),
      episodes: (season.folder ?? [])
        .map((episode, eIdx) => ({ episode, eIdx }))
        .filter(({ episode }) => !!matchTrack(episode.folder, config.match))
        .map(({ episode, eIdx }) => ({
          name: stripTags(episode.title) || `Серия ${eIdx + 1}`,
          episodeId: numberFromTitle(episode.title, eIdx),
        })),
    }))
    .filter(({ episodes }) => episodes.length > 0);

  if (!seasons.length) {
    throw new Error(`${voice.title}: no episodes found on kinogo`);
  }

  const lastSeason = seasons.find(({ seasonId }) => seasonId === voice.lastSeasonId);
  const hasLastEpisode = lastSeason?.episodes.some(({ episodeId }) => episodeId === voice.lastEpisodeId);

  return {
    ...voice,
    seasons,
    lastSeasonId: hasLastEpisode ? voice.lastSeasonId : seasons[0].seasonId,
    lastEpisodeId: hasLastEpisode ? voice.lastEpisodeId : seasons[0].episodes[0].episodeId,
  };
};

const loadPlaylist = async (track: CinemarTrack, embedUrl: string) => {
  const { origin } = new URL(embedUrl);
  const res = await customFetch(`${origin}/api/playlist/load`, {
    method: 'POST',
    // a string payload goes as a JSON string, quotes included - sent bare it is refused
    body: JSON.stringify(track.data),
    headers: headersFor(embedUrl, {
      'Content-Type': 'application/json',
      Accept: 'application/json',
      Referer: embedUrl,
      Origin: origin,
    }),
  });

  const json = await res.json() as { file?: string; thumbnails?: string; error?: string };

  if (!json.file) {
    throw new Error(json.error || 'cinemar returned no stream');
  }

  return { ...json, file: json.file, origin };
};

const toVideo = async (
  { file, thumbnails, origin }: { file: string; thumbnails?: string; origin: string }
): Promise<FilmVideoInterface> => {
  let streams: FilmStreamInterface[] = [];

  try {
    streams = parseMasterPlaylist(file, await fetchText(file, headersFor(file)));
  } catch {
    // the master playlist alone still plays, just without a quality choice
  }

  if (!streams.length) {
    streams = [{ url: file, quality: 'HLS' }];
  }

  return {
    streams,
    storyboardUrl: thumbnails ? `${origin}${thumbnails}` : undefined,
  };
};

const resolveTrack = async (
  source: ExternalSource,
  find: (tree: CinemarTrack[]) => CinemarTrack | undefined
): Promise<FilmVideoInterface> => {
  let loaded = await getTree(source);
  let track = find(loaded.tree);

  if (!track) {
    throw new Error('This episode is not available on kinogo');
  }

  try {
    return await toVideo(await loadPlaylist(track, loaded.embedUrl));
  } catch {
    // the payloads may have expired with the embed token - take a fresh playlist once
    loaded = await getTree(source, true);
    track = find(loaded.tree);

    if (!track) {
      throw new Error('This episode is not available on kinogo');
    }

    return toVideo(await loadPlaylist(track, loaded.embedUrl));
  }
};

export const getExternalStreamsByEpisodeId = async (
  film: FilmInterface,
  voice: FilmVoiceInterface,
  seasonId: string,
  episodeId: string
): Promise<FilmVideoInterface> => {
  const { source, config } = findVoiceConfig(film, voice);

  return resolveTrack(source, (tree) => findEpisodeTrack(tree, config.match, seasonId, episodeId));
};

export const getExternalStreamsByVoice = async (
  film: FilmInterface,
  voice: FilmVoiceInterface
): Promise<FilmVideoInterface> => {
  const { source, config } = findVoiceConfig(film, voice);

  // movies: the playlist is a flat list of voice tracks
  return resolveTrack(source, (tree) => matchTrack(tree, config.match));
};
