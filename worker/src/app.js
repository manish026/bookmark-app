import { digest, parseLinks } from './digest.js';
import { lesson, parseLesson } from './lesson.js';
import { groups, notes, parseGroupLinks, parseNotes, parsePiece, piece } from './piece.js';
import { ApiError } from './sarvam.js';
import { parsePart, speak, verifyPart } from './speak.js';

const MAX_BODY = 200_000;

const json = (status, body) =>
  Response.json(body, { status, headers: { 'cache-control': 'no-store' } });

/** Path -> [check the body, do the work, check that needs the key]. */
const routes = {
  '/digest': [parseLinks, digest],
  '/groups': [parseGroupLinks, groups],
  '/lesson': [parseLesson, lesson],
  '/notes': [parseNotes, notes],
  '/piece': [parsePiece, piece],
  '/speak': [parsePart, speak, verifyPart],
};

/** Reads the body, refusing more than MAX_BODY bytes even without a length. */
async function readBody(request) {
  const chunks = [];
  let size = 0;
  for await (const chunk of request.body ?? []) {
    size += chunk.length;
    if (size > MAX_BODY) throw new ApiError(413, 'too_large');
    chunks.push(chunk);
  }
  try {
    return JSON.parse(await new Blob(chunks).text());
  } catch {
    throw new ApiError(400, 'bad_request');
  }
}

/**
 * Routes one request. `allow(client, voice)` says whether the quota has room
 * for it and for speaking `voice` characters.
 */
export async function handle(request, env, { allow, fetcher }) {
  try {
    const { pathname } = new URL(request.url);
    if (pathname === '/health') return json(200, { ok: true });
    const route = Object.hasOwn(routes, pathname) ? routes[pathname] : null;
    if (!route) throw new ApiError(404, 'not_found');
    if (request.method !== 'POST') throw new ApiError(405, 'method_not_allowed');
    if (!env.SARVAM_API_KEY) throw new ApiError(503, 'not_configured');

    const [parse, run, verify] = route;
    const input = parse(await readBody(request));
    await verify?.(input, env);
    // Only valid requests count, and they count before the model is called.
    const client = request.headers.get('cf-connecting-ip') ?? 'unknown';
    const voice = pathname === '/speak' ? input.text.length : 0;
    if (!(await allow(client, voice))) throw new ApiError(429, 'daily_limit');
    const result = await run(input, env, fetcher);
    return result instanceof Response ? result : json(200, result);
  } catch (error) {
    if (error instanceof ApiError) {
      return json(error.status, { error: error.code });
    }
    console.error('unexpected', error?.name);
    return json(500, { error: 'internal' });
  }
}
