import { DurableObject } from 'cloudflare:workers';
import { handle } from './app.js';
import { take } from './quota.js';

/** One instance counts every request, so the daily total is exact. */
export class Quota extends DurableObject {
  async allow(client, limits) {
    const day = new Date().toISOString().slice(0, 10);
    const next = take(await this.ctx.storage.get('counts'), day, client, limits);
    if (next === null) return false;
    await this.ctx.storage.put('counts', next);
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
      total: Number(env.DAILY_TOTAL),
      perClient: Number(env.DAILY_PER_CLIENT),
    };
    const quota = env.QUOTA.get(env.QUOTA.idFromName('global'));
    return handle(request, env, {
      allow: async (client) => quota.allow(await hash(client), limits),
      fetcher: fetch,
    });
  },
};
