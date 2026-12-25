# Link summaries and tags

**Why:** saved links get forgotten. A short summary and topic tags on every
link make it readable at a glance, and are the base for later work: summary
notifications, topic groups, reminders and audio.

## Decided with the owner

- Firebase stays on the free plan, so no Cloud Functions.
- A Cloudflare Worker holds the Sarvam key (`worker/`).
- Summaries in English and Hindi. This is the first AI feature to build.

## Approaches

1. **Phone reads the page, Worker calls Sarvam (chosen).** Many sites block
   data centre addresses but not phones, and the app already has a safe
   fetcher. The Worker stays small.
2. Worker reads the page too. Less traffic from the phone, but more blocked
   sites, and the Worker would fetch any address it is given.
3. App calls Sarvam directly. Rejected: the key could be read from the APK.

## How it works

1. A link is saved and its title loads, as before.
2. `SummaryRunner` sees a link with no summary. `HttpArticleReader` reads the
   public text (for YouTube, the video description), at most 12,000 characters.
   With little text, the title and description are used, except for a video:
   YouTube returns empty subtitle files to apps, so the card says the summary is
   of the description, and a video without one gets no summary.
3. `WorkerLinkSummarizer` posts it to `/summarize`. Sarvam-105B returns both
   summaries and 2 to 4 tags as JSON, which the Worker checks.
4. `applySummary` stores `summary`, `summaryHi`, `summaryAttempts`, and sets
   the tags only if the link has none.
5. The card shows the summary with an English / Hindi switch.

## Rules

- A summary problem never affects saving.
- Offline, busy or over the daily limit: no attempt is used; it runs again when
  the list changes, the app resumes or it restarts.
- Other failures, such as a page that does not load: one attempt each time the
  app is opened, 3 in all. Too little text: not tried again.
- Archived links are not summarised. Links saved before this feature are.
- Off when `SUMMARY_API_URL` is not set, and on web (it cannot read pages).

## Left for later

Push notifications, topic groups and their summary, reminders, audio, voice
questions, and tying the limit to a signed-in user.

`firebase/firestore.rules` gained the three fields: deploy the rules before
signed-in users get this version, or their summary writes are refused.
