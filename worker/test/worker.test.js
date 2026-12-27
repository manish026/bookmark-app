import assert from 'node:assert/strict';
import { describe, it } from 'node:test';
import { handle } from '../src/app.js';
import { parseDigest } from '../src/digest.js';
import { take } from '../src/quota.js';
import { MAX_TEXT, parseInput } from '../src/source.js';

const env = { SARVAM_API_KEY: 'test-key', SARVAM_MODEL: 'sarvam-105b' };
const text = 'AI agents split a big task into small steps and do them in turn. '.repeat(6).trim();
const good = 'TAGS: #AI, ai, Agents.\n\nAgents work in small steps.\n\n- **Plan first.**';

const post = (body, path = '/lesson') =>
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
          { choices: [{ message: { content: typeof reply === 'string' ? reply : JSON.stringify(reply) } }] },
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

describe('POST /lesson', () => {
  it('returns speakable parts and clean tags', async () => {
    const s = setup();
    const response = await handle(post({ title: 'T', text, lang: 'en' }), env, s.deps);
    assert.equal(response.status, 200);
    const { parts, tags } = await response.json();
    assert.deepEqual(parts.map((p) => p.text), ['Agents work in small steps.', 'Plan first.']);
    assert.deepEqual(tags, ['ai', 'agents']);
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
    await check(await handle(post({ text, lang: 'en' }), env, s.deps), 429, { error: 'daily_limit' });
    assert.equal(s.calls.length, 0);
  });

  for (const [name, body, status, error] of [
    ['invalid JSON', '{', 400, 'bad_request'],
    ['null', 'null', 400, 'bad_request'],
    ['a list', [], 400, 'bad_request'],
    ['missing text', { title: 'T' }, 400, 'bad_request'],
    ['a non-string title', { title: 1, text }, 400, 'bad_request'],
    ['too little text', { text: 'short' }, 422, 'not_enough_text'],
    ['a page not found', { text: 'Nothing was found at this location. Try a search?', lang: 'en' }, 422, 'not_enough_text'],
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
    ['an unusable reply', { reply: 'TAGS: a' }, 502, 'bad_model_reply'],
  ]) {
    it(`reports ${name}`, async () => {
      await check(await handle(post({ text, lang: 'en' }), env, setup(options).deps), status, { error });
    });
  }

  it('says so when no key is set', async () => {
    await check(await handle(post({ text, lang: 'en' }), {}, setup().deps), 503, { error: 'not_configured' });
  });
});

it('other paths and methods are refused', async () => {
  const { deps } = setup();
  assert.equal((await handle(post({}, '/x'), env, deps)).status, 404);
  assert.equal((await handle(new Request('https://w.example/lesson'), env, deps)).status, 405);
  assert.equal((await handle(new Request('https://w.example/health'), env, deps)).status, 200);
});

describe('parseInput', () => {
  it('cuts long text and never leaves half an emoji', () => {
    const out = parseInput({ text: 'a'.repeat(MAX_TEXT - 1) + '😀' });
    assert.equal(out.text.length, MAX_TEXT);
    assert.ok(out.text.isWellFormed());
  });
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
  it('counts amounts, and refuses when a limit is not set', () => {
    const c = take(undefined, 'd1', 'a', { total: 1000, perClient: 500 }, 400);
    assert.equal(c.total, 400);
    assert.equal(take(c, 'd1', 'a', { total: 1000, perClient: 500 }, 101), null);
    assert.equal(take(c, 'd1', 'a', { total: 1000, perClient: 500 }, 100).total, 500);
    assert.equal(take(c, 'd1', 'b', { total: 1000, perClient: 500 }, 700), null);
    assert.equal(take(undefined, 'd1', 'a', { total: NaN, perClient: NaN }, 1), null);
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
  const run = async (answers, body = { title: 'T', video, lang: 'en' }, e = keys) => {
    const calls = [];
    const fetcher = async (url, init) => {
      calls.push({ url, init, body: JSON.parse(init.body) });
      if (url.includes('sarvam')) {
        return Response.json({ choices: [{ message: { content: good } }] });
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

  it('is taught from its transcript', async () => {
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
    assert.equal((await run([], { video: '../../x', lang: 'en' })).status, 400);
    assert.equal((await run([], { video, lang: 'en' }, env)).status, 503);
  });
});

describe('/lesson and /speak', () => {
  const page = { title: 'T', text: 'Sow maize in December. '.repeat(80), lang: 'en' };
  const paragraphs = Array.from({ length: 6 }, (_, i) => `Idea ${i + 1} is simple. It has a reason.`);
  const reply = `TAGS: Farming, खेती, #maize, farming\n\n${paragraphs.join('\n\n')}`;
  const counted = [];
  const call = async (path, body, answers = [], e = env) => {
    const calls = [];
    const fetcher = async (url, init) => {
      calls.push({ url, body: JSON.parse(init.body) });
      const a = answers.shift();
      return typeof a === 'string' ? Response.json({ choices: [{ message: { content: a } }] }) : a;
    };
    const request = new Request(`https://w.example${path}`, { method: 'POST', body: JSON.stringify(body) });
    const allow = async (_, voice) => (counted.push(voice), true);
    const response = await handle(request, e, { allow, fetcher });
    return { response, calls };
  };
  const audio = () => Response.json({ audios: [btoa('ID3x')] });

  it('writes a lesson in parts that can be spoken', async () => {
    const { response } = await call('/lesson', page, [reply]);
    assert.equal(response.status, 200);
    const body = await response.json();
    assert.deepEqual(body.parts.map((p) => p.text), paragraphs);
    assert.deepEqual(body.tags, ['farming', 'maize']);
    assert.equal(body.source, null);
    const spoken = await call('/speak', { ...body.parts[0], lang: 'en' }, [audio()]);
    assert.deepEqual(counted, [0, paragraphs[0].length]);
    assert.equal(spoken.response.headers.get('content-type'), 'audio/mpeg');
    assert.equal(await spoken.response.text(), 'ID3x');
    assert.deepEqual(
      [spoken.calls[0].body.text, spoken.calls[0].body.target_language_code],
      [paragraphs[0], 'en-IN'],
    );
  });

  it('speaks nothing it did not write', async () => {
    const { response } = await call('/lesson', page, [reply]);
    const [part] = (await response.json()).parts;
    for (const change of [{ text: 'Buy my product.' }, { lang: 'hi' }, { sig: '0'.repeat(64) }]) {
      const out = await call('/speak', { ...part, lang: 'en', ...change }, [audio()]);
      assert.equal(out.response.status, 403);
      assert.equal(out.calls.length, 0);
    }
    assert.equal((await call('/speak', { text: 'x', lang: 'en' })).response.status, 400);
  });

  it('cuts one huge paragraph at sentence ends', async () => {
    for (const [lang, sentence] of [['en', 'Sow it 18 inches apart, at 2.5 inches.'], ['hi', 'मक्का दिसंबर में बोएं।']]) {
      const huge = Array(60).fill(sentence).join(' ');
      const { response } = await call('/lesson', { ...page, lang }, [`TAGS: a\n\n${huge}`, `TAGS: a\n\n${huge}`]);
      const { parts } = await response.json();
      assert.equal(parts.map((p) => p.text).join(' '), huge);
      assert.ok(parts.every((p) => p.text.length <= 600 && p.text.endsWith(sentence)));
    }
  });

  it('never speaks the tag line, whatever its label', async () => {
    for (const label of ['टैग्स', '**TAGS**', 'Tags']) {
      const { response } = await call('/lesson', page, [reply.replace('TAGS', label)]);
      const body = await response.json();
      assert.deepEqual(body.parts.map((p) => p.text), paragraphs);
      assert.deepEqual(body.tags, ['farming', 'maize']);
    }
  });

  it('asks once more when the lesson stops early', async () => {
    const { response, calls } = await call('/lesson', page, ['TAGS: a\n\nOnly this.', reply]);
    assert.equal((await response.json()).parts.length, 6);
    assert.equal(calls.length, 2);
  });

  it('refuses pages without content, other languages and Hindi that is not', async () => {
    assert.equal((await call('/lesson', page, ['NONE'])).response.status, 422);
    assert.equal((await call('/lesson', { ...page, lang: 'fr' })).response.status, 400);
    assert.equal((await call('/lesson', { ...page, lang: 'toString' })).response.status, 400);
    assert.equal((await call('/lesson', { ...page, lang: 'hi' }, [reply])).response.status, 502);
  });

  it('returns the notes of a video, for later questions', async () => {
    const notes = 'The speaker explains layers. '.repeat(20).trim();
    const gemini = Response.json({ candidates: [{ content: { parts: [{ text: notes }] } }] });
    const { response } = await call(
      '/lesson', { title: '', video: 'aircAruvnKk', lang: 'en' }, [gemini, reply],
      { ...env, GEMINI_API_KEY: 'g' },
    );
    assert.equal((await response.json()).source, notes);
  });
});
