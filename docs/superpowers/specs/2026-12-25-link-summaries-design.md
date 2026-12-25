# Link summaries and tags

**Why:** saved links get forgotten. A short summary and topic tags make a
link readable at a glance, and are the base for later work: summary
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

The first version summarised every saved link. The owner found that wasteful,
so a summary is now written only when the user asks.

1. A link is saved and its title loads, as before. Nothing is summarised.
2. The card has a **Summarise** button. It opens `SummarySheet`, which runs
   `SummarizeBookmark`.
3. `HttpArticleReader` reads the public text, at most 12,000 characters. With
   little text, the title and description are used. For a video it reads the
   description: YouTube returns empty subtitle files to apps, so the sheet says
   the summary is of the description, and a video without one gets no summary.
4. `WorkerLinkSummarizer` posts it to `/summarize`. Sarvam-105B returns both
   summaries and 2 to 4 tags as JSON, which the Worker checks.
5. `applySummary` stores `summary` and `summaryHi`, and sets the tags only if
   the link has none. The button then reads **Summary** and opens the stored
   text without a new request.

## Rules

- The list never shows or requests a summary by itself.
- Asking again while one is being written waits for the same request.
- A failure stores nothing; the sheet offers to try again, except when the page
  has too little text.
- Off when `SUMMARY_API_URL` is not set, and on web (it cannot read pages).

## Left for later

Push notifications, topic groups and their summary, reminders, audio, voice
questions, and tying the limit to a signed-in user.

`firebase/firestore.rules` gained the two fields: deploy the rules before
signed-in users get this version, or their summary writes are refused.
