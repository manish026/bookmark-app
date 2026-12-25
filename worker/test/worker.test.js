import assert from 'node:assert/strict';
import { describe, it } from 'node:test';
import { handle } from '../src/app.js';
import { parseDigest } from '../src/digest.js';
import { take } from '../src/quota.js';
import { MAX_TEXT, parseInput, parseReply } from '../src/summarize.js';

const env = { SARVAM_API_KEY: 'test-key', SARVAM_MODEL: 'sarvam-105b' };
const text = 'AI agents split a big task into small steps and do them in turn.';
const good = {
  has_content: true,
  en: { gist: 'Agents work in small steps.', points: ['- Plan first.', ''] },
  hi: { gist: 'एजेंट छोटे चरणों में काम करते हैं।', points: ['पहले योजना बनाएं।'] },
  tags: ['#AI', 'ai', 'Agents'],
};

const post = (body, path = '/summarize') =>
  new Request(`https://w.example${path}`, {
    method: 'POST',
    body: typeof body === 'string' ? body : JSON.stringify(body),
    headers: { 'cf-connecting-ip': '203.0.113.9' },
  });

function setup({ reply = good, status = 200, allowed = true, fail } = {}) {
  const calls = [];
  const clients = [];
  return {
    calls,
    clients,
    deps: {
      allow: async (c) => (clients.push(c), allowed),
      fetcher: async (url, init) => {
        calls.push({ url, init, body: JSON.parse(init.body) });
        if (fail) throw new TypeError('network');
        return Response.json(
          { choices: [{ message: { content: JSON.stringify(reply) } }] },
          { status },
        );
      },
    },
  };
}

async function check(response, status, body) {
  assert.equal(response.status, status);
  assert.deepEqual(await response.json(), body);
}

describe('POST /summarize', () => {
  it('returns both summaries and clean tags', async () => {
    const s = setup();
    await check(await handle(post({ title: 'T', text }), env, s.deps), 200, {
      summary: {
        en: 'Agents work in small steps.\n• Plan first.',
        hi: 'एजेंट छोटे चरणों में काम करते हैं।\n• पहले योजना बनाएं।',
      },
      tags: ['ai', 'agents'],
    });
    assert.deepEqual(s.clients, ['203.0.113.9']);
    const { url, init, body } = s.calls[0];
    assert.equal(url, 'https://api.sarvam.ai/v1/chat/completions');
    assert.equal(init.headers['api-subscription-key'], 'test-key');
    assert.equal(body.model, 'sarvam-105b');
    assert.equal(body.reasoning_effort, null);
    assert.deepEqual(JSON.parse(body.messages[1].content), { title: 'T', text });
  });

  it('refuses over the daily limit without calling the model', async () => {
    const s = setup({ allowed: false });
    await check(await handle(post({ text }), env, s.deps), 429, { error: 'daily_limit' });
    assert.equal(s.calls.length, 0);
  });

  for (const [name, body, status, error] of [
    ['invalid JSON', '{', 400, 'bad_request'],
    ['null', 'null', 400, 'bad_request'],
    ['a list', [], 400, 'bad_request'],
    ['missing text', { title: 'T' }, 400, 'bad_request'],
    ['a non-string title', { title: 1, text }, 400, 'bad_request'],
    ['too little text', { text: 'short' }, 422, 'not_enough_text'],
    ['a huge body', { text: 'a'.repeat(200_001) }, 413, 'too_large'],
  ]) {
    it(`refuses ${name} without using quota`, async () => {
      const s = setup();
      await check(await handle(post(body), env, s.deps), status, { error });
      assert.equal(s.clients.length, 0);
      assert.equal(s.calls.length, 0);
    });
  }

  for (const [name, options, status, error] of [
    ['a model rate limit', { status: 429 }, 503, 'model_busy'],
    ['a refused key', { status: 403 }, 502, 'model_error'],
    ['a network error', { fail: true }, 504, 'model_unreachable'],
    ['an unusable reply', { reply: { tags: [] } }, 502, 'bad_model_reply'],
  ]) {
    it(`reports ${name}`, async () => {
      await check(await handle(post({ text }), env, setup(options).deps), status, { error });
    });
  }

  it('says so when no key is set', async () => {
    await check(await handle(post({ text }), {}, setup().deps), 503, { error: 'not_configured' });
  });
});

it('other paths and methods are refused', async () => {
  const { deps } = setup();
  assert.equal((await handle(post({}, '/x'), env, deps)).status, 404);
  assert.equal((await handle(new Request('https://w.example/summarize'), env, deps)).status, 405);
  assert.equal((await handle(new Request('https://w.example/health'), env, deps)).status, 200);
});

describe('parseInput', () => {
  it('cuts long text and never leaves half an emoji', () => {
    const out = parseInput({ text: 'a'.repeat(MAX_TEXT - 1) + '😀' });
    assert.equal(out.text.length, MAX_TEXT);
    assert.ok(out.text.isWellFormed());
  });
});

describe('parseReply', () => {
  it('accepts a fenced reply', () => {
    assert.equal(parseReply('```json\n' + JSON.stringify(good) + '\n```').tags.length, 2);
  });
  it('drops a Hindi summary that is not Hindi', () => {
    assert.equal(parseReply(JSON.stringify({ ...good, hi: { gist: 'Agents', points: [] } })).summary.hi, null);
  });
  it('keeps whole points within what the app can store', () => {
    const points = Array(5).fill('p'.repeat(300));
    const { en } = parseReply(JSON.stringify({ ...good, en: { gist: 'G', points } })).summary;
    assert.equal(en.split('\n').length, 4);
    assert.ok(en.length <= 1000);
  });
  it('refuses a page without content', () => {
    assert.throws(() => parseReply(JSON.stringify({ ...good, has_content: false })), { status: 422 });
  });
  it('drops bad tags and keeps at most four', () => {
    const tags = ['', 3, 'x'.repeat(41), 'a', 'b', 'c', 'd', 'e'];
    assert.deepEqual(parseReply(JSON.stringify({ ...good, tags })).tags, ['a', 'b', 'c', 'd']);
  });
  for (const bad of [null, 'no', '[]', '{"en":{"gist":""}}', JSON.stringify({ ...good, en: { gist: 'x'.repeat(1001) } })]) {
    it(`refuses ${String(bad).slice(0, 20)}`, () => {
      assert.throws(() => parseReply(bad), { code: 'bad_model_reply' });
    });
  }
});

describe('take', () => {
  const limits = { total: 3, perClient: 2 };
  it('limits each client and the total, and resets the next day', () => {
    let c = take(undefined, 'd1', 'a', limits);
    c = take(c, 'd1', 'a', limits);
    assert.equal(take(c, 'd1', 'a', limits), null);
    c = take(c, 'd1', 'b', limits);
    assert.equal(c.total, 3);
    assert.equal(take(c, 'd1', 'c', limits), null);
    assert.deepEqual(take(c, 'd2', 'a', limits), { day: 'd2', total: 1, clients: { a: 1 } });
  });
});

describe('POST /digest', () => {
  const links = [{ title: 'Agents' }, { title: 'Goa trip', text: 'Beaches' }, { title: 'LLMs' }];
  const topic = (name, links, en = 'About it.') => ({ name, links, summary_en: en, summary_hi: 'इसके बारे में।' });

  it('groups all links with one model call', async () => {
    const s = setup({ reply: { topics: [topic('Travel', [2]), topic('AI', [1, 3])] } });
    const summary = { en: 'About it.', hi: 'इसके बारे में।' };
    await check(await handle(post({ links }, '/digest'), env, s.deps), 200, {
      topics: [
        { name: 'AI', summary, links: [0, 2] },
        { name: 'Travel', summary, links: [1] },
      ],
    });
    assert.equal(s.calls.length, 1);
    assert.equal(s.clients.length, 1);
  });

  for (const [name, body] of [
    ['no list', {}],
    ['an empty list', { links: [] }],
    ['too many links', { links: Array(41).fill({ title: 'T' }) }],
    ['a bad title', { links: [{ title: 1 }] }],
    ['null', 'null'],
  ]) {
    it(`refuses ${name}`, async () => {
      const s = setup();
      await check(await handle(post(body, '/digest'), env, s.deps), 400, { error: 'bad_request' });
      assert.equal(s.clients.length, 0);
    });
  }

  it('keeps every link exactly once', () => {
    const out = parseDigest(
      JSON.stringify({ topics: [topic('AI', [1, 1, 9, 'x']), topic('ai', [2]), topic('', [3])] }),
      4,
    );
    assert.deepEqual(out.topics.map((t) => [t.name, t.links]), [['AI', [0, 1]], ['Other', [2, 3]]]);
  });

  it('refuses a reply with no topics', () => {
    assert.throws(() => parseDigest('{"topics":[]}', 1), { code: 'bad_model_reply' });
  });
});

describe('a YouTube video', () => {
  const video = 'aircAruvnKk';
  const keys = { ...env, GEMINI_API_KEY: 'g-key' };
  const notes = 'The speaker explains layers. '.repeat(10);
  const run = async (answers, body = { title: 'T', video }, e = keys) => {
    const calls = [];
    const fetcher = async (url, init) => {
      calls.push({ url, init, body: JSON.parse(init.body) });
      if (url.includes('sarvam')) {
        return Response.json({ choices: [{ message: { content: JSON.stringify(good) } }] });
      }
      const [status, text] = answers.shift();
      return Response.json(
        status === 200 ? { candidates: [{ content: { parts: [{ text }] } }] } : { error: { message: text } },
        { status },
      );
    };
    const response = await handle(post(body), e, { allow: async () => true, fetcher });
    return { status: response.status, body: await response.json(), calls };
  };

  it('is summarised from its transcript', async () => {
    const { status, calls } = await run([[200, notes]]);
    assert.equal(status, 200);
    const [gemini, sarvam] = calls;
    assert.equal(gemini.init.headers['x-goog-api-key'], 'g-key');
    assert.ok(!gemini.url.includes('g-key'));
    const [part] = gemini.body.contents[0].parts;
    assert.equal(part.fileData.fileUri, `https://www.youtube.com/watch?v=${video}`);
    assert.deepEqual(part.videoMetadata.contentLayers, ['TRANSCRIPT']);
    assert.equal(JSON.parse(sarvam.body.messages[1].content).text, notes.trim());
  });

  it('tries the next model when one is busy', async () => {
    const { status, calls } = await run([[503, 'busy'], [200, notes]]);
    assert.equal(status, 200);
    assert.notEqual(calls[0].url, calls[1].url);
  });

  for (const [name, answers, status, error] of [
    ['no speech', [[200, 'NONE']], 422, 'no_transcript'],
    ['a private video', [[403, 'no permission']], 422, 'no_transcript'],
    ['a refused key', [[400, 'API_KEY_INVALID']], 502, 'model_error'],
    ['two busy models', [[503, ''], [429, '']], 503, 'model_busy'],
  ]) {
    it(`reports ${name} without asking Sarvam`, async () => {
      const out = await run(answers);
      assert.deepEqual([out.status, out.body], [status, { error }]);
      assert.ok(!out.calls.some((c) => c.url.includes('sarvam')));
    });
  }

  it('needs a real id and a key', async () => {
    assert.equal((await run([], { video: '../../x' })).status, 400);
    assert.equal((await run([], { video }, env)).status, 503);
  });
});
