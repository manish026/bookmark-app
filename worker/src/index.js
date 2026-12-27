import { DurableObject } from 'cloudflare:workers';
import { handle } from './app.js';
import { take } from './quota.js';

/** One instance counts every request, so the daily total is exact. */
export class Quota extends DurableObject {
  /** `voice` is how many characters the request has spoken; often 0. */
  async allow(client, voice, limits) {
    const day = new Date().toISOString().slice(0, 10);
    const { storage } = this.ctx;
    const counts = take(await storage.get('counts'), day, client, limits.requests);
    const spoken = take(await storage.get('voice'), day, client, limits.voice, voice);
    if (counts === null || (voice > 0 && spoken === null)) return false;
    await storage.put(voice > 0 ? { counts, voice: spoken } : { counts });
    return true;
  }
}

/** Addresses are stored only as a hash. */
async function hash(text) {
  const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(text));
  return [...new Uint8Array(digest).slice(0, 8)]
    .map((b) => b.toString(16).padStart(2, '0'))
    .join('');
}

export default {
  fetch(request, env) {
    const limits = {
      requests: {
        total: Number(env.DAILY_TOTAL),
        perClient: Number(env.DAILY_PER_CLIENT),
      },
      voice: {
        total: Number(env.DAILY_VOICE_TOTAL),
        perClient: Number(env.DAILY_VOICE_PER_CLIENT),
      },
    };
    const quota = env.QUOTA.get(env.QUOTA.idFromName('global'));
    return handle(request, env, {
      allow: async (client, voice) => quota.allow(await hash(client), voice, limits),
      fetcher: fetch,
    });
  },
};
