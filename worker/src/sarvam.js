// The one place that calls Sarvam.

const SARVAM_URL = 'https://api.sarvam.ai/v1/chat/completions';

/** An error with the HTTP status and code the client gets. */
export class ApiError extends Error {
  constructor(status, code) {
    super(code);
    this.status = status;
    this.code = code;
  }
}

/** Sends one chat request and returns the text of the reply. */
export async function ask(request, env, fetcher = fetch) {
  let response;
  try {
    response = await fetcher(SARVAM_URL, {
      method: 'POST',
      headers: {
        'content-type': 'application/json',
        'api-subscription-key': env.SARVAM_API_KEY,
      },
      body: JSON.stringify({ model: env.SARVAM_MODEL ?? 'sarvam-105b', ...request }),
      signal: AbortSignal.timeout(45000),
    });
  } catch {
    throw new ApiError(504, 'model_unreachable');
  }
  if (!response.ok) {
    // The status only: Sarvam's error text could repeat page content.
    console.error(`sarvam answered ${response.status}`);
    await response.body?.cancel();
    throw response.status === 429
      ? new ApiError(503, 'model_busy')
      : new ApiError(502, 'model_error');
  }
  const data = await response.json().catch(() => null);
  return data?.choices?.[0]?.message?.content;
}

/** Parses a JSON reply, with or without a code fence. */
export function parseJson(content) {
  if (typeof content !== 'string') throw new ApiError(502, 'bad_model_reply');
  try {
    return JSON.parse(
      content.trim().replace(/^```(?:json)?\s*/i, '').replace(/\s*```$/, ''),
    );
  } catch {
    throw new ApiError(502, 'bad_model_reply');
  }
}

export const oneLine = (s) =>
  typeof s === 'string' ? s.replace(/\s+/g, ' ').trim() : '';

/** Real Hindi, or null. */
export const hindi = (s) => (/[\u0900-\u097F]/.test(s) ? s : null);
