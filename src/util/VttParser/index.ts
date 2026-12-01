import { DEFAULT_SERVICE, services } from 'Api/index';
import webvtt from 'node-webvtt';

import { normalizeVtt, resolveStoryboardPart } from './normalize';

export interface VTTItem {
  start: number
  end: number
  part: string
}

export interface ParsedVTTItem {
  identifier: string;
  start: number;
  end: number;
  text: string;
}

export interface ParsedVTTResult {
  cues: ParsedVTTItem[]
  valid: boolean
}

export const vttLoader = async (url: string, isOffline?: boolean) => {
  if (isOffline) {
    const response = await fetch(`file://${url}`);

    return await response.text();
  }

  return await services[DEFAULT_SERVICE].getRequest(url);
};

export const storyboardParser = async (storyboardUrl: string): Promise<VTTItem[]> => {
  const storyboardData = await vttLoader(storyboardUrl);
  const result: VTTItem[] = [];
  const parsedStoryboard = webvtt.parse(normalizeVtt(storyboardData)) as ParsedVTTResult;

  if (parsedStoryboard.valid) {
    parsedStoryboard.cues.forEach(({ start, end, text }) => {
      result.push({
        start,
        end,
        part: resolveStoryboardPart(text, storyboardUrl),
      });
    });
  }

  return result;
};

export const timeToSeconds = (seconds: string): number => {
  const time: string[] = seconds.split(':');

  return time[0] && time[1] && time[2]
    ? +time[0] * 60 * 60 + +time[1] * 60 + +time[2]
    : 0;
};
