# Lesson Worker

A small Cloudflare Worker (free plan) between the app and Sarvam. It holds the
Sarvam key, so the key is never in the app.

`POST /lesson` with `{"title": "…", "text": "…", "lang": "en"}` (or `"hi"`)
explains the page in simple words, as parts to be spoken one by one:

```json
{"parts": [{"text": "…", "sig": "…"}], "tags": ["ai", "agents"], "source": null}
```

For a YouTube video send `"video": "<11-character id>"` instead of `text`: Google's
Gemini writes notes from the transcript, Sarvam teaches from them, and `source`
holds the notes. 422 `no_transcript` means the video has no speech or cannot be
read. Google gets only the public video address.

`POST /speak` with a part's `text` and `sig` and the `lang` returns it as MP3. It
speaks only parts this Worker signed (403 `bad_signature` otherwise), so nobody can
use it as a free voice service. The signature is made with the Sarvam key: after a
new key, the app writes unfinished lessons again.

`POST /digest` with `{"links": [{"title": "…", "text": "…"}]}` (at most 40)
groups them by topic in one model call. `links` are positions in the request:

```json
{"topics": [{"name": "AI", "summary": {"en": "…", "hi": "…"}, "links": [0, 2]}]}
```

Errors are `{"error": "<code>"}`: 400 `bad_request`, 413 `too_large`,
422 `not_enough_text`, 429 `daily_limit`, 502 `model_error` or
`bad_model_reply`, 503 `model_busy` or `not_configured`,
504 `model_unreachable`. `GET /health` returns `{"ok": true}`.

## Limits and privacy

- The endpoint needs no sign-in, because guests get lessons too. Anyone who
  finds the URL can call it, so the daily limits in `wrangler.toml` are what
  protect the Sarvam credits: `DAILY_TOTAL` requests for everyone and
  `DAILY_PER_CLIENT` for one network address (kept only as a hash). Voice is
  nearly all of the cost, so `DAILY_VOICE_TOTAL` and `DAILY_VOICE_PER_CLIENT`
  also limit the characters spoken. All reset at 00:00 UTC.
- The app sends the page's title and public text to this Worker, which sends
  them to Sarvam. The Worker stores and logs neither.

## Run and deploy

```sh
npm install
npm test
echo 'SARVAM_API_KEY=<key>' > .dev.vars   # gitignored; local runs only
npm run dev

npx wrangler login
npx wrangler deploy
npx wrangler secret put SARVAM_API_KEY    # paste the key when asked
npx wrangler secret put GEMINI_API_KEY    # YouTube videos; aistudio.google.com/apikey
```

Then build the app with the URL that `deploy` prints:

```sh
cd ../app
flutter build apk --release --dart-define=SUMMARY_API_URL=https://bookmark-ai.<you>.workers.dev
```

Without `SUMMARY_API_URL` the app works as before, with no lessons.
