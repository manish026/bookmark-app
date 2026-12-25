// Checks what a lesson is made from: a page's text or a YouTube video.
import { ApiError } from './sarvam.js';
import { isVideoId } from './video.js';

export const MAX_TEXT = 40000;
export const MIN_TEXT = 40;
const MAX_TITLE = 300;

/** Checks the body and returns {title, text} cut to size, or {title, video}. */
export function parseInput(body) {
  if (body === null || typeof body !== 'object' || Array.isArray(body)) {
    throw new ApiError(400, 'bad_request');
  }
  const { title = '', text, video } = body;
  if (video !== undefined) {
    if (typeof title !== 'string' || !isVideoId(video)) {
      throw new ApiError(400, 'bad_request');
    }
    return { title: title.trim().slice(0, MAX_TITLE).toWellFormed(), video };
  }
  if (typeof title !== 'string' || typeof text !== 'string') {
    throw new ApiError(400, 'bad_request');
  }
  const clean = text.trim();
  if (clean.length < MIN_TEXT) throw new ApiError(422, 'not_enough_text');
  return {
    title: title.trim().slice(0, MAX_TITLE).toWellFormed(),
    text: clean.slice(0, MAX_TEXT).toWellFormed(),
  };
}
