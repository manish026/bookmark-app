// Speaks one part of a lesson. Only text this Worker wrote and signed is
// spoken, so the address is no free voice service on the owner's key.
import { ApiError } from './sarvam.js';

const SPEECH_URL = 'https://api.sarvam.ai/text-to-speech';
const MODEL = 'bulbul:v4-flash';
const VOICE = 'ishita_enhi_companion';
const encoder = new TextEncoder();

const hmacKey = (env) =>
  crypto.subtle.importKey(
    'raw',
    encoder.encode(`lesson-part:${env.SARVAM_API_KEY}`),
    { name: 'HMAC', hash: 'SHA-256' },
    false,
    ['sign', 'verify'],
  );

const message = (text, lang) => encoder.encode(`${lang}\n${text}`);

/** The signature of a part, in hex. */
export async function sign(text, lang, env) {
  const mac = await crypto.subtle.sign('HMAC', await hmacKey(env), message(text, lang));
  return [...new Uint8Array(mac)].map((b) => b.toString(16).padStart(2, '0')).join('');
}

/** Checks the shape of the body; speak() checks the signature. */
export function parsePart(body) {
  const { text, lang, sig } = body ?? {};
  if (
    typeof text !== 'string' || !text || text.length > 2000 ||
    typeof lang !== 'string' ||
    typeof sig !== 'string' || !/^[0-9a-f]{64}$/.test(sig)
  ) {
    throw new ApiError(400, 'bad_request');
  }
  return { text, lang, sig };
}

/** Throws unless this Worker signed the part. */
export async function verifyPart({ text, lang, sig }, env) {
  const mac = Uint8Array.from(sig.match(/../g), (h) => parseInt(h, 16));
  if (!(await crypto.subtle.verify('HMAC', await hmacKey(env), mac, message(text, lang)))) {
    throw new ApiError(403, 'bad_signature');
  }
}

/** The part as MP3. */
export async function speak({ text, lang }, env, fetcher) {
  let response;
  try {
    response = await fetcher(SPEECH_URL, {
      method: 'POST',
      headers: {
        'content-type': 'application/json',
        'api-subscription-key': env.SARVAM_API_KEY,
      },
      body: JSON.stringify({
        text,
        target_language_code: `${lang}-IN`,
        model: env.SPEECH_MODEL ?? MODEL,
        speaker: env.SPEECH_VOICE ?? VOICE,
        output_audio_codec: 'mp3',
      }),
      signal: AbortSignal.timeout(45000),
    });
  } catch {
    throw new ApiError(504, 'model_unreachable');
  }
  if (!response.ok) {
    console.error(`sarvam speech answered ${response.status}`);
    await response.body?.cancel();
    throw response.status === 429
      ? new ApiError(503, 'model_busy')
      : new ApiError(502, 'model_error');
  }
  const audio = (await response.json().catch(() => null))?.audios?.[0];
  if (typeof audio !== 'string' || !audio) throw new ApiError(502, 'bad_model_reply');
  return new Response(
    Uint8Array.from(atob(audio), (c) => c.charCodeAt(0)),
    { headers: { 'content-type': 'audio/mpeg', 'cache-control': 'no-store' } },
  );
}
