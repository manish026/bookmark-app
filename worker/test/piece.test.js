import assert from 'node:assert/strict';
import { describe, it } from 'node:test';
import { handle } from '../src/app.js';
import { coverNumbers, parseGroups, parsePieceReply, parseRefs } from '../src/piece.js';

const env = { SARVAM_API_KEY: 'secret-sarvam', GEMINI_API_KEY: 'secret-gemini' };
const chat = (content) => Response.json({ choices: [{ message: { content } }] });

/** Calls the Worker; `answer(request, n)` plays the model. */
async function call(path, body, answer) {
  const sent = [];
  const response = await handle(
    new Request(`http://w${path}`, { method: 'POST', body: JSON.stringify(body) }),
    env,
    {
      allow: async () => true,
      fetcher: async (_, init) => {
        const request = JSON.parse(init.body);
        sent.push(request);
        return answer(request, sent.length);
      },
    },
  );
  return { status: response.status, body: await response.json(), sent };
}

const written = `TITLE: Growing maize

## When to plant
Plant in October. One says December.

## Seed
Use 7 kilos of seed per acre.`;
const refs = (...lists) =>
  JSON.stringify({ paragraphs: lists.map((sources, i) => ({ number: i + 1, sources })) });
const sources = [
  { title: 'A', text: 'Plant in October. Use 7 kilos.' },
  { title: 'B', text: 'Plant in December. Use 9 kilos.' },
];
const isRefs = (request) => request.response_format !== undefined;

describe('/groups', () => {
  const links = ['a', 'b', 'c'].map((title) => ({ title }));
  const reply = (...groups) => JSON.stringify({ groups });
  const group = (list, name_en = 'Maize', name_hi = 'मक्का') => ({ links: list, name_en, name_hi });

  it('keeps the fuller of two answers', async () => {
    const { status, body } = await call('/groups', { links }, (_, n) =>
      chat(n === 1 ? reply() : reply(group([1, 3]))));
    assert.equal(status, 200);
    assert.deepEqual(body, { groups: [{ name: { en: 'Maize', hi: 'मक्का' }, links: [0, 2] }] });
  });

  it('works when one of the two fails, and fails when both do', async () => {
    const one = await call('/groups', { links }, (_, n) =>
      n === 1 ? new Response('', { status: 500 }) : chat(reply(group([1, 2]))));
    assert.equal(one.body.groups.length, 1);
    const none = await call('/groups', { links }, () => new Response('', { status: 429 }));
    assert.equal(none.status, 503);
  });

  it('drops links that do not exist, repeat or stand alone', () => {
    assert.deepEqual(
      parseGroups(reply(group([1, 1, 9]), group([1, 2]), group([2, 3]), group([3], '')), 3)
        .map((g) => g.links),
      [[0, 1]],
    );
  });

  it('needs two links', async () => {
    const { status, sent } = await call('/groups', { links: [{ title: 'a' }] }, () => chat(''));
    assert.equal(status, 400);
    assert.equal(sent.length, 0);
  });
});

describe('/notes', () => {
  it('returns a short page as it is, without a model', async () => {
    const text = 'Maize needs water. '.repeat(20).trim();
    const { body, sent } = await call('/notes', { title: 'A', text }, () => chat(''));
    assert.equal(body.notes, text);
    assert.equal(sent.length, 0);
  });

  it('takes notes on a long page and refuses an error page', async () => {
    const text = 'Maize needs water. '.repeat(400);
    const good = await call('/notes', { title: 'A', text }, () => chat('Note. '.repeat(60)));
    assert.match(good.body.notes, /^Note\./);
    assert.equal((await call('/notes', { title: 'A', text }, () => chat('NONE'))).status, 422);
  });
});

describe('/piece', () => {
  const answer = (request) => chat(isRefs(request) ? refs([1, 2], [1]) : written);

  it('returns headed parts with references that can be spoken', async () => {
    const { status, body } = await call('/piece', { lang: 'en', sources }, answer);
    assert.equal(status, 200);
    assert.equal(body.title, 'Growing maize');
    assert.deepEqual(body.parts.map(({ heading, refs: r }) => [heading, r]), [
      ['When to plant', [0, 1]],
      ['Seed', [0]],
    ]);
    const { text, sig } = body.parts[1];
    const spoken = await handle(
      new Request('http://w/speak', { method: 'POST', body: JSON.stringify({ text, sig, lang: 'en' }) }),
      env,
      { allow: async () => true, fetcher: async () => Response.json({ audios: ['AAAA'] }) },
    );
    assert.equal(spoken.status, 200);
  });

  it('writes again when the reply cannot be used', async () => {
    let n = 0;
    const { status } = await call('/piece', { lang: 'en', sources }, (request) =>
      isRefs(request) ? answer(request) : chat(n++ ? written : 'Sorry'));
    assert.equal(status, 200);
  });

  it('refuses English where Hindi was asked for', async () => {
    assert.equal((await call('/piece', { lang: 'hi', sources }, answer)).status, 502);
  });

  it('refuses one source, too many, or an unknown language', async () => {
    for (const body of [
      { lang: 'en', sources: sources.slice(1) },
      { lang: 'en', sources: Array(7).fill(sources[0]) },
      { lang: 'toString', sources },
      { lang: 'en', sources: [sources[0], { title: 'B', text: ' ' }] },
    ]) {
      assert.equal((await call('/piece', body, answer)).status, 400);
    }
  });

  it('keeps an opening paragraph out of the title', () => {
    const { title, sections } = parsePieceReply(
      'शीर्षक: मक्का\nमक्का एक फसल है।\n\n## बीज\nबीज 7 किलो लें।', 'hi');
    assert.equal(title, 'मक्का');
    assert.deepEqual(sections, [
      { heading: '', text: 'मक्का एक फसल है।' },
      { heading: 'बीज', text: 'बीज 7 किलो लें।' },
    ]);
  });

  it('ignores references to sources that do not exist', () => {
    assert.deepEqual(parseRefs(refs([2, 2, 5, 0], [1]), 3, 2), [[1], [0], []]);
  });

  it('credits the source of every number', () => {
    assert.deepEqual(coverNumbers([0], 'Use 7 to 9 kilos', sources), [0, 1]);
    assert.deepEqual(coverNumbers([0], 'Use 7 or 55 kilos', sources), [0]);
  });
});
