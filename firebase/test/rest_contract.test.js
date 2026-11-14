// Replays the exact REST requests built by the Swift FirestoreRestClient
// (native/BookmarkShareCore) against the Firestore + Auth emulators, which
// enforce the real firestore.rules. Run via:
//   (cd native/BookmarkShareCore && swift test)   # generates the fixture
//   npx firebase emulators:exec --only auth,firestore --project demo-bookmark \
//     "node --test test/rest_contract.test.js"
import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { before, describe, it } from 'node:test';

const PROJECT_ID = 'demo-bookmark';
const AUTH = 'http://127.0.0.1:9099';
const FIRESTORE = 'http://127.0.0.1:8080';
const FIXTURE = new URL(
  '../../native/BookmarkShareCore/Tests/Fixtures/generated/rest_requests.json',
  import.meta.url,
);

const fixture = JSON.parse(readFileSync(FIXTURE, 'utf8'));
const byName = Object.fromEntries(fixture.cases.map((c) => [c.name, c]));
const SOURCES = ['youtube', 'reddit', 'instagram', 'substack', 'x', 'web'];

async function signUp(email) {
  const res = await fetch(
    `${AUTH}/identitytoolkit.googleapis.com/v1/accounts:signUp?key=fake-api-key`,
    {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ email, password: 'password123', returnSecureToken: true }),
    },
  );
  assert.equal(res.status, 200, await res.clone().text());
  const json = await res.json();
  return { uid: json.localId, token: json.idToken };
}

/** Sends the fixture request, rewriting uid/token placeholders. */
async function send(c, { uid, token }) {
  const headers = { ...c.headers };
  if (token) {
    headers.Authorization = headers.Authorization.replaceAll(fixture.tokenPlaceholder, token);
  } else {
    delete headers.Authorization;
  }
  const res = await fetch(c.url, {
    method: c.method,
    headers,
    body: c.body.replaceAll(fixture.uidPlaceholder, uid),
  });
  const text = await res.text();
  let json;
  try {
    json = JSON.parse(text);
  } catch {
    json = undefined;
  }
  return { status: res.status, text, json };
}

const docUrl = (uid, id) =>
  `${FIRESTORE}/v1/projects/${PROJECT_ID}/databases/(default)/documents/users/${uid}/bookmarks/${id}`;

async function readDoc(user, id, token = user.token) {
  const res = await fetch(docUrl(user.uid, id), {
    headers: { Authorization: `Bearer ${token}` },
  });
  return { status: res.status, json: await res.json() };
}

describe('Swift REST client vs real security rules', () => {
  let alice;
  let bob;

  before(async () => {
    const stamp = Date.now();
    alice = await signUp(`alice${stamp}@example.com`);
    bob = await signUp(`bob${stamp}@example.com`);
    assert.notEqual(alice.uid, bob.uid);
  });

  it('fixture covers every source, long URL and duplicate', () => {
    const sources = new Set(fixture.cases.map((c) => c.source));
    for (const s of SOURCES) assert.ok(sources.has(s), `missing source ${s}`);
    assert.equal(byName.longUrl.rawUrl.length, 2048);
    assert.equal(byName.duplicate.id, byName.normal.id);
  });

  it('doc id is sha256(normalizedUrl) and source matches host', () => {
    for (const c of fixture.cases) {
      assert.equal(createHash('sha256').update(c.normalizedUrl, 'utf8').digest('hex'), c.id, c.name);
      assert.match(c.id, /^[0-9a-f]{64}$/);
      assert.ok(c.url.endsWith('/documents:commit'));
      assert.ok(
        JSON.parse(c.body).writes[0].update.name.endsWith(`/users/${fixture.uidPlaceholder}/bookmarks/${c.id}`),
      );
    }
    assert.equal(byName.normal.normalizedUrl, 'https://example.com/articles/1?a=1&b=2');
    assert.equal(byName.youtube.normalizedUrl, 'https://youtu.be/dQw4w9WgXcQ');
    assert.equal(byName.x.normalizedUrl, 'https://x.com/user/status/123');
    assert.equal(byName.web.normalizedUrl, 'https://example.org/Path/%C3%A9');
  });

  for (const name of ['normal', ...SOURCES, 'longUrl']) {
    it(`accepts new bookmark: ${name}`, async () => {
      const c = byName[name];
      const res = await send(c, alice);
      assert.equal(res.status, 200, res.text);
      assert.ok(Array.isArray(res.json.writeResults));

      const stored = await readDoc(alice, c.id);
      assert.equal(stored.status, 200);
      assert.equal(
        stored.json.name,
        `projects/${PROJECT_ID}/databases/(default)/documents/users/${alice.uid}/bookmarks/${c.id}`,
      );
      const f = stored.json.fields;
      // Exactly the keys BookmarkMapper.toMap emits for a bookmark with no
      // title/description/imageUrl/siteName (and no `id` field).
      assert.deepEqual(Object.keys(f).sort(), [
        'createdAt', 'metadataAttempts', 'metadataStatus', 'normalizedUrl', 'savedFrom',
        'schemaVersion', 'source', 'status', 'updatedAt', 'url',
      ]);
      assert.equal(f.url.stringValue, c.rawUrl);
      assert.equal(f.normalizedUrl.stringValue, c.normalizedUrl);
      assert.equal(f.source.stringValue, c.source);
      assert.equal(f.metadataStatus.stringValue, 'pending');
      assert.equal(f.status.stringValue, 'unread');
      assert.equal(f.savedFrom.stringValue, 'share');
      // Dart _int accepts num; Firestore int64 is returned as integerValue string.
      assert.equal(f.metadataAttempts.integerValue, '0');
      assert.equal(f.schemaVersion.integerValue, '1');
      // Dart _time requires a real Timestamp.
      for (const k of ['createdAt', 'updatedAt']) {
        assert.ok(f[k].timestampValue, `${k} must be timestampValue`);
        const t = Date.parse(f[k].timestampValue);
        assert.ok(Math.abs(Date.now() - t) < 60_000, `${k} is a server time`);
      }
      assert.equal(f.createdAt.timestampValue, f.updatedAt.timestampValue);
    });
  }

  it('duplicate re-save is reported as already-exists and leaves doc untouched', async () => {
    const first = byName.normal;
    const before = await readDoc(alice, first.id);
    assert.equal(before.status, 200);

    // Same request again, and the differently spelled URL with the same id.
    for (const c of [first, byName.duplicate]) {
      const res = await send(c, alice);
      console.log(`duplicate(${c.name}) actual: HTTP ${res.status} ${res.json?.error?.status} :: ${res.json?.error?.message}`);
      // Swift treats 409 / 412 / error.status == ALREADY_EXISTS as success.
      const swiftTreatsAsExists =
        res.status === 409 || res.status === 412 || res.json?.error?.status === 'ALREADY_EXISTS';
      assert.ok(swiftTreatsAsExists, `Swift client would throw on HTTP ${res.status}: ${res.text}`);
    }

    const after = await readDoc(alice, first.id);
    assert.deepEqual(after.json.fields, before.json.fields);
  });

  it('accepts a scheme-uppercase raw URL (rules scheme check is case-insensitive)', async () => {
    const c = byName.upperScheme;
    assert.equal(c.normalizedUrl, 'https://example.com/upper');
    const res = await send(c, alice);
    assert.equal(res.status, 200, res.text);
  });

  it('rejects another user\'s token', async () => {
    const c = byName.normal;
    // Bob writes into Alice's path.
    const res = await send(byName.youtube, { uid: alice.uid, token: bob.token });
    assert.equal(res.status, 403, res.text);
    assert.equal(res.json.error.status, 'PERMISSION_DENIED');
    const stored = await readDoc(alice, byName.youtube.id);
    assert.equal(stored.json.fields.url.stringValue, byName.youtube.rawUrl); // still alice's own doc
    // Bob writes under a path nobody has written yet.
    const fresh = await send({ ...c, body: c.body }, { uid: bob.uid, token: alice.token });
    assert.equal(fresh.status, 403, fresh.text);
  });

  it('rejects a request with no token', async () => {
    const res = await send(byName.reddit, { uid: 'someone', token: null });
    assert.equal(res.status, 403, res.text);
    assert.equal(res.json.error.status, 'PERMISSION_DENIED');
  });
});
