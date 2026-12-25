# Firestore schema and native inbox contract

Source of truth for every writer of bookmark documents (Dart `BookmarkMapper`
and the Swift iOS/macOS share extension via the Firestore REST API).

## Document

Path: `users/{uid}/bookmarks/{id}`

`{id}` = lowercase hex SHA-256 of `normalizedUrl` (UTF-8). The id is NOT also
stored as a field.

| Field | Firestore type | Required | Values / notes |
|---|---|---|---|
| `url` | string | yes | URL exactly as shared, <= 2048 chars |
| `normalizedUrl` | string | yes | tracking params stripped, host lowercased, fragment removed |
| `source` | string | yes | `youtube`, `reddit`, `instagram`, `substack`, `x`, `web` |
| `title` | string | no | omit when unknown (do not write null) |
| `description` | string | no | omit when unknown |
| `imageUrl` | string | no | omit when unknown |
| `siteName` | string | no | omit when unknown |
| `summary` | string | no | machine-written English summary, <= 1000 chars; omit when unknown. Extension never writes it |
| `summaryHi` | string | no | the same in Hindi, <= 1000 chars |
| `summaryAttempts` | integer | no | 0..10, omit when 0; the app stops at 3 |
| `metadataStatus` | string | yes | `pending`, `complete`, `partial`, `failed`. Extension writes `pending` |
| `metadataAttempts` | integer | yes | starts at `0` |
| `status` | string | yes | `unread` (extension writes `unread`), `read`, `archived`. Mutable |
| `isFavorite` | boolean | no | `true` when favourite; OMIT when false (clearing deletes the field). Extension never writes it |
| `tags` | array of string | no | at most 20 tags, each 1..40 chars, normalised by the app (`TagNormalizer`: trimmed, one leading `#` stripped, commas to spaces, whitespace collapsed, lowercase). OMIT when empty (clearing deletes the field). Extension never writes it |
| `createdAt` | timestamp | yes | first save time; REST: `timestampValue` (RFC 3339 UTC) |
| `updatedAt` | timestamp | yes | last change; extension sets equal to `createdAt` |
| `savedFrom` | string | yes | `share` (extension), `add` |
| `schemaVersion` | integer | yes | `1` |

REST example (`PATCH .../documents/users/{uid}/bookmarks/{id}`), integers are
`integerValue` strings:

```json
{"fields": {
  "url": {"stringValue": "https://youtu.be/x?utm_source=a"},
  "normalizedUrl": {"stringValue": "https://youtu.be/x"},
  "source": {"stringValue": "youtube"},
  "metadataStatus": {"stringValue": "pending"},
  "metadataAttempts": {"integerValue": "0"},
  "status": {"stringValue": "unread"},
  "createdAt": {"timestampValue": "2026-11-14T10:00:00Z"},
  "updatedAt": {"timestampValue": "2026-11-14T10:00:00Z"},
  "savedFrom": {"stringValue": "share"},
  "schemaVersion": {"integerValue": "1"}
}}
```

Dedupe rule for writers: if the document already exists, do NOT overwrite it.
Use a `currentDocument.exists=false` precondition on create (HTTP 409/412
means it already exists: treat as success). The Dart client bumps only
`updatedAt` on re-save, so a re-save never resets `isFavorite`, `tags` or
`status`.

Favourite, status and tag changes (`setFavorite`, `setStatus`, `setTags`)
are field-level `update`s of that one field plus `updatedAt` (concurrent
changes of different fields never undo each other). They are local-first
like every write: they go through the same late-rejection tracking
(`rejectedAmong`) and, while unsent, count as unsynced (`hasPendingWrites`).

Security rules accept `isFavorite` only as a bool and `tags` only as a list
of at most 20 strings of 1..40 characters without line breaks (each of the
20 positions is checked explicitly; the rules language has no loops). The
rules count characters, the app counts UTF-16 code units, so the app is
never looser. `status` must be `unread`, `read` or `archived`. On update,
`createdAt`, `url`, `normalizedUrl` and `source` are immutable; everything
else may change.

### Reader tolerance (Dart)

Unknown enum strings fall back to `source=web`, `metadataStatus=pending`,
`status=unread`, `savedFrom=add`. A missing or non-bool `isFavorite` reads as
false; a missing or non-list `tags` reads as empty and non-string elements
are dropped. Missing optional fields, wrong-typed fields
and unknown extra fields are ignored. A document without `url` and
`normalizedUrl` is skipped. Missing timestamps fall back to the read time.

### Queries

- List: `orderBy createdAt desc` (+ `startAfterDocument`), `limit`.
- Enrichment backlog: `where metadataStatus == "pending"` (the attempts cap is
  applied client-side to avoid a composite index).
- Views (library, unread, favourites, archive), source and tag filters,
  search and sort are applied in memory by `BookmarkFilter` over the loaded
  list; no extra queries or indexes.

## Native inbox channel (iOS/macOS)

Channel: `MethodChannel('dev.bookmarkinbox.app/inbox')`, implemented by the
runner app (Swift) over the App Group container. On other platforms there is
no handler and Dart treats `MissingPluginException` as an empty inbox.

Draining is two-phase so a share is never lost between the native inbox and
the Dart pending queue. Delivery is at-least-once; Dart dedupes identical
`url`+`uid` pairs, so re-delivery is harmless.

Method `drainBegin` (no arguments) returns a `Map`:

```
{"token": String, "items": List<Map>}
```

The native side atomically moves the pending inbox lines into a file
`inbox.processing-<token>` WITHOUT deleting them. The reply also re-includes
the items of every older `inbox.processing-*` file that was never committed
(they are merged into the new token's file), so a Dart crash between begin and
commit re-delivers them on the next `drainBegin`. With nothing queued, `items`
is empty (a token is still returned and may be committed). Each item:

| Key | Type | Required | Notes |
|---|---|---|---|
| `url` | String | yes | URL as shared |
| `queuedAt` | int | no | milliseconds since epoch (UTC); defaults to now |
| `uid` | String | no | Firebase uid active in the extension when queued; omitted for guest saves |

Method `drainCommit` with arguments `{"token": String}` deletes the processing
file covered by that token, returning null. Dart calls it only after every
item is stored in its pending queue. It is idempotent: an unknown or already
committed token is a success. A missing or non-String `token` is a
`bad_args` error. I/O errors on either method are `inbox_io` errors. There is
no destructive `drain` method any more.

Items without `url` are ignored. Dart enqueues each item into the pending
queue tagged with the item's `uid`, else the uid passed to `drainNativeInbox`,
else untagged. Tagged items only ever flush into that same account; untagged
items may flush into whichever account signs in.

The share extension writes its inbox line before attempting the Firestore
write and removes it after the write succeeds. If the app drained the line in
between, the app re-saves the same deterministic document id, which is a
no-op.

Pending queue storage: SharedPreferences key `bookmarks_data.pending_queue.v1`,
JSON list of `{url, savedFrom, queuedAt (ms epoch), uid?}`.
