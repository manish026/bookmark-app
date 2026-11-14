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
| `metadataStatus` | string | yes | `pending`, `complete`, `partial`, `failed`. Extension writes `pending` |
| `metadataAttempts` | integer | yes | starts at `0` |
| `status` | string | yes | `unread` (extension writes `unread`), reserved `read`, `archived` |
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
`updatedAt` on re-save.

### Reader tolerance (Dart)

Unknown enum strings fall back to `source=web`, `metadataStatus=pending`,
`status=unread`, `savedFrom=add`. Missing optional fields, wrong-typed fields
and unknown extra fields are ignored. A document without `url` and
`normalizedUrl` is skipped. Missing timestamps fall back to the read time.

### Queries

- List: `orderBy createdAt desc` (+ `startAfterDocument`), `limit`.
- Enrichment backlog: `where metadataStatus == "pending"` (the attempts cap is
  applied client-side to avoid a composite index).

## Native inbox channel (iOS/macOS)

Channel: `MethodChannel('dev.bookmarkinbox.app/inbox')`, implemented by the
runner app (Swift) over the App Group container. On other platforms there is
no handler and Dart treats `MissingPluginException` as an empty inbox.

Method `drain` (no arguments). The native side must atomically read AND clear
the inbox, then return `List<Map>`:

| Key | Type | Required | Notes |
|---|---|---|---|
| `url` | String | yes | URL as shared |
| `queuedAt` | int | no | milliseconds since epoch (UTC); defaults to now |
| `uid` | String | no | Firebase uid active in the extension when queued, if known |

Items without `url` are ignored. Dart enqueues each item into the pending
queue tagged with the item's `uid`, else the uid passed to `drainNativeInbox`,
else untagged. Tagged items only ever flush into that same account; untagged
items may flush into whichever account signs in. Identical `url`+`uid` pairs
are deduplicated. Return an empty list when there is nothing to drain.

Pending queue storage: SharedPreferences key `bookmarks_data.pending_queue.v1`,
JSON list of `{url, savedFrom, queuedAt (ms epoch), uid?}`.
