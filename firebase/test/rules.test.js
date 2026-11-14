import { readFileSync } from 'node:fs';
import { after, before, beforeEach, describe, it } from 'node:test';
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} from '@firebase/rules-unit-testing';
import {
  collection,
  deleteDoc,
  doc,
  getDoc,
  getDocs,
  limit,
  orderBy,
  query,
  setDoc,
  Timestamp,
  updateDoc,
} from 'firebase/firestore';

const PROJECT_ID = 'demo-bookmark';
const ALICE = 'alice';
const BOB = 'bob';
const ID = 'a'.repeat(64);
const ID2 = 'b'.repeat(64);

let env;

before(async () => {
  env = await initializeTestEnvironment({
    projectId: PROJECT_ID,
    firestore: {
      rules: readFileSync(new URL('../firestore.rules', import.meta.url), 'utf8'),
    },
  });
});

after(async () => {
  await env.cleanup();
});

beforeEach(async () => {
  await env.clearFirestore();
});

const aliceDb = () => env.authenticatedContext(ALICE).firestore();
const bobDb = () => env.authenticatedContext(BOB).firestore();
const anonDb = () => env.unauthenticatedContext().firestore();
const ref = (db, uid = ALICE, id = ID) => doc(db, 'users', uid, 'bookmarks', id);

function valid(overrides = {}) {
  const now = Timestamp.now();
  return {
    url: 'https://example.com/a?utm_source=x',
    normalizedUrl: 'https://example.com/a',
    source: 'web',
    title: 'Title',
    description: 'Desc',
    imageUrl: 'https://example.com/i.png',
    siteName: 'Example',
    metadataStatus: 'pending',
    metadataAttempts: 0,
    status: 'unread',
    createdAt: now,
    updatedAt: now,
    savedFrom: 'share',
    schemaVersion: 1,
    ...overrides,
  };
}

/** Seed a document bypassing rules. */
async function seed(data = valid(), uid = ALICE, id = ID) {
  await env.withSecurityRulesDisabled(async (ctx) => {
    await setDoc(ref(ctx.firestore(), uid, id), data);
  });
}

describe('authentication and ownership', () => {
  it('denies unauthenticated read', async () => {
    await seed();
    await assertFails(getDoc(ref(anonDb())));
  });

  it('denies unauthenticated create', async () => {
    await assertFails(setDoc(ref(anonDb()), valid()));
  });

  it('denies unauthenticated delete', async () => {
    await seed();
    await assertFails(deleteDoc(ref(anonDb())));
  });

  it('allows owner to create', async () => {
    await assertSucceeds(setDoc(ref(aliceDb()), valid()));
  });

  it('allows owner to read', async () => {
    await seed();
    await assertSucceeds(getDoc(ref(aliceDb())));
  });

  it("denies another user reading owner's bookmark", async () => {
    await seed();
    await assertFails(getDoc(ref(bobDb())));
    await assertFails(getDoc(ref(bobDb(), ALICE)));
  });

  it("denies another user creating in owner's collection", async () => {
    await assertFails(setDoc(ref(bobDb(), ALICE), valid()));
  });

  it("denies another user updating owner's bookmark", async () => {
    await seed();
    await assertFails(updateDoc(ref(bobDb(), ALICE), { title: 'hijack' }));
  });

  it("denies another user deleting owner's bookmark", async () => {
    await seed();
    await assertFails(deleteDoc(ref(bobDb(), ALICE)));
  });
});

describe('queries', () => {
  it('allows owner list ordered by createdAt desc with limit', async () => {
    await seed(valid(), ALICE, ID);
    await seed(valid(), ALICE, ID2);
    const q = query(
      collection(aliceDb(), 'users', ALICE, 'bookmarks'),
      orderBy('createdAt', 'desc'),
      limit(20),
    );
    const snap = await assertSucceeds(getDocs(q));
    if (snap.size !== 2) throw new Error(`expected 2 docs, got ${snap.size}`);
  });

  it("denies listing another user's bookmarks", async () => {
    await seed();
    const q = query(
      collection(bobDb(), 'users', ALICE, 'bookmarks'),
      orderBy('createdAt', 'desc'),
    );
    await assertFails(getDocs(q));
  });

  it('denies unauthenticated listing', async () => {
    await seed();
    await assertFails(getDocs(collection(anonDb(), 'users', ALICE, 'bookmarks')));
  });
});

describe('other paths denied', () => {
  it('denies owner reading users/{uid} doc', async () => {
    await assertFails(getDoc(doc(aliceDb(), 'users', ALICE)));
  });

  it('denies owner writing users/{uid} doc', async () => {
    await assertFails(setDoc(doc(aliceDb(), 'users', ALICE), { name: 'a' }));
  });

  it('denies owner writing other collections', async () => {
    await assertFails(setDoc(doc(aliceDb(), 'other', 'x'), { a: 1 }));
  });

  it('denies owner reading other collections', async () => {
    await assertFails(getDoc(doc(aliceDb(), 'other', 'x')));
  });

  it('denies owner writing other subcollections under the user', async () => {
    await assertFails(setDoc(doc(aliceDb(), 'users', ALICE, 'settings', 'x'), { a: 1 }));
  });

  it('denies deeper nesting under a bookmark', async () => {
    await assertFails(
      setDoc(doc(aliceDb(), 'users', ALICE, 'bookmarks', ID, 'notes', 'n'), { a: 1 }),
    );
  });

  it('denies listing users collection', async () => {
    await assertFails(getDocs(collection(aliceDb(), 'users')));
  });
});

describe('document id format', () => {
  const bad = {
    'too short': 'a'.repeat(63),
    'too long': 'a'.repeat(65),
    'uppercase hex': 'A'.repeat(64),
    'non-hex chars': 'g'.repeat(64),
    'with dash': `${'a'.repeat(63)}-`,
  };
  for (const [name, id] of Object.entries(bad)) {
    it(`rejects id: ${name}`, async () => {
      await assertFails(setDoc(ref(aliceDb(), ALICE, id), valid()));
    });
  }

  it('accepts 64 lowercase hex id with digits', async () => {
    const id = '0123456789abcdef'.repeat(4);
    await assertSucceeds(setDoc(ref(aliceDb(), ALICE, id), valid()));
  });
});

describe('field validation', () => {
  const accept = async (overrides) =>
    assertSucceeds(setDoc(ref(aliceDb()), valid(overrides)));
  const reject = async (overrides) =>
    assertFails(setDoc(ref(aliceDb()), valid(overrides)));
  const omit = (field) => {
    const d = valid();
    delete d[field];
    return assertFails(setDoc(ref(aliceDb()), d));
  };

  it('rejects unknown top-level field', () => reject({ extra: 'x' }));
  it('accepts optional id field only if present as string', () => accept({ id: ID }));

  for (const f of [
    'url',
    'normalizedUrl',
    'source',
    'metadataStatus',
    'status',
    'createdAt',
    'updatedAt',
    'savedFrom',
    'schemaVersion',
  ]) {
    it(`rejects missing required field ${f}`, () => omit(f));
  }

  // url
  it('accepts http url', () => accept({ url: 'http://example.com' }));
  it('accepts https url', () => accept({ url: 'https://example.com' }));
  it('accepts url of exactly 2048 chars', () =>
    accept({ url: 'https://' + 'a'.repeat(2040) }));
  it('rejects url of 2049 chars', () => reject({ url: 'https://' + 'a'.repeat(2041) }));
  it('rejects empty url', () => reject({ url: '' }));
  it('accepts uppercase scheme', () => accept({ url: 'HTTPS://example.com/a' }));
  it('accepts mixed-case http scheme', () => accept({ url: 'HtTp://example.com/a' }));
  it('rejects ftp url', () => reject({ url: 'ftp://example.com' }));
  it('rejects javascript url', () => reject({ url: 'javascript:alert(1)' }));
  it('rejects non-string url', () => reject({ url: 42 }));
  it('rejects url with scheme not at start', () => reject({ url: 'x https://a.com' }));

  // normalizedUrl
  it('accepts normalizedUrl of 2048 chars', () =>
    accept({ normalizedUrl: 'a'.repeat(2048) }));
  it('rejects normalizedUrl of 2049 chars', () =>
    reject({ normalizedUrl: 'a'.repeat(2049) }));
  it('rejects non-string normalizedUrl', () => reject({ normalizedUrl: 1 }));

  // enums
  for (const s of ['youtube', 'reddit', 'instagram', 'substack', 'x', 'web']) {
    it(`accepts source ${s}`, () => accept({ source: s }));
  }
  it('rejects source other', () => reject({ source: 'other' }));
  it('rejects non-string source', () => reject({ source: 1 }));

  for (const s of ['pending', 'complete', 'partial', 'failed']) {
    it(`accepts metadataStatus ${s}`, () => accept({ metadataStatus: s }));
  }
  it('rejects bad metadataStatus', () => reject({ metadataStatus: 'done' }));

  for (const s of ['unread', 'read', 'archived']) {
    it(`accepts status ${s}`, () => accept({ status: s }));
  }
  it('rejects bad status', () => reject({ status: 'deleted' }));

  for (const s of ['share', 'add']) {
    it(`accepts savedFrom ${s}`, () => accept({ savedFrom: s }));
  }
  it('rejects bad savedFrom', () => reject({ savedFrom: 'import' }));

  // numbers
  it('accepts schemaVersion 1', () => accept({ schemaVersion: 1 }));
  it('accepts schemaVersion 5', () => accept({ schemaVersion: 5 }));
  it('rejects schemaVersion 0', () => reject({ schemaVersion: 0 }));
  it('rejects non-int schemaVersion', () => reject({ schemaVersion: 1.5 }));
  it('rejects string schemaVersion', () => reject({ schemaVersion: '1' }));

  it('accepts metadataAttempts 0', () => accept({ metadataAttempts: 0 }));
  it('accepts metadataAttempts 10', () => accept({ metadataAttempts: 10 }));
  it('rejects metadataAttempts 11', () => reject({ metadataAttempts: 11 }));
  it('rejects metadataAttempts -1', () => reject({ metadataAttempts: -1 }));
  it('rejects non-int metadataAttempts', () => reject({ metadataAttempts: 2.5 }));

  // optional strings
  for (const [field, max] of [
    ['title', 300],
    ['description', 1000],
    ['siteName', 300],
    ['imageUrl', 2048],
  ]) {
    it(`accepts ${field} of max length`, () => accept({ [field]: 'a'.repeat(max) }));
    it(`rejects ${field} over max length`, () => reject({ [field]: 'a'.repeat(max + 1) }));
    it(`accepts null ${field}`, () => accept({ [field]: null }));
    it(`accepts absent ${field}`, async () => {
      const d = valid();
      delete d[field];
      await assertSucceeds(setDoc(ref(aliceDb()), d));
    });
    it(`rejects non-string ${field}`, () => reject({ [field]: 5 }));
  }

  // timestamps
  it('rejects string createdAt', () => reject({ createdAt: '2026-01-01' }));
  it('rejects string updatedAt', () => reject({ updatedAt: '2026-01-01' }));
  it('rejects numeric updatedAt', () => reject({ updatedAt: 1700000000 }));
});

describe('updates', () => {
  beforeEach(async () => {
    await seed();
  });

  it('allows mutable field updates', async () => {
    await assertSucceeds(
      updateDoc(ref(aliceDb()), {
        title: 'New',
        metadataStatus: 'complete',
        metadataAttempts: 1,
        status: 'read',
        updatedAt: Timestamp.now(),
      }),
    );
  });

  it('rejects createdAt change', async () => {
    await assertFails(
      updateDoc(ref(aliceDb()), { createdAt: Timestamp.fromMillis(1000) }),
    );
  });

  it('rejects url change', async () => {
    await assertFails(updateDoc(ref(aliceDb()), { url: 'https://other.com' }));
  });

  it('rejects normalizedUrl change', async () => {
    await assertFails(updateDoc(ref(aliceDb()), { normalizedUrl: 'https://other.com' }));
  });

  it('rejects source change', async () => {
    await assertFails(updateDoc(ref(aliceDb()), { source: 'youtube' }));
  });

  it('rejects invalid value on update', async () => {
    await assertFails(updateDoc(ref(aliceDb()), { status: 'bogus' }));
  });

  it('rejects unknown field on update', async () => {
    await assertFails(updateDoc(ref(aliceDb()), { extra: 1 }));
  });

  it('allows full-document re-save keeping immutable fields (dedupe)', async () => {
    const snap = await getDoc(ref(aliceDb()));
    const old = snap.data();
    await assertSucceeds(
      setDoc(
        ref(aliceDb()),
        valid({
          createdAt: old.createdAt,
          url: old.url,
          normalizedUrl: old.normalizedUrl,
          source: old.source,
          updatedAt: Timestamp.now(),
        }),
      ),
    );
  });

  it('rejects full-document overwrite with different createdAt', async () => {
    await assertFails(setDoc(ref(aliceDb()), valid({ createdAt: Timestamp.fromMillis(5) })));
  });
});

describe('delete', () => {
  it('allows owner delete', async () => {
    await seed();
    await assertSucceeds(deleteDoc(ref(aliceDb())));
  });

  it('allows owner delete of non-existent doc', async () => {
    await assertSucceeds(deleteDoc(ref(aliceDb())));
  });
});
