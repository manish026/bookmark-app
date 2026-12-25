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
3. `HttpArticleReader` reads the public text, at most 40,000 characters. With
   little text, the title and description are used. A
   YouTube video is different: YouTube gives apps no subtitles, so the app sends
   the video id, Gemini (Google's API reads public videos) writes notes from the
   transcript, and Sarvam summarises those. No speech, no summary; the title is
   never used to guess.
4. `WorkerLinkSummarizer` posts it to `/summarize`. Sarvam-105B returns the
   main message and 3 to 5 concrete points in both languages, and 2 to 4 tags,
   as JSON, which the Worker checks. An error or login page is refused. Points
   replaced a one-line summary that the owner found of little use.
5. `applySummary` stores `summary` and `summaryHi`, and sets the tags only if
   the link has none. The button then reads **Summary** and opens the stored
   text without a new request.

## Rules

- The list never shows or requests a summary by itself.
- Asking again while one is being written waits for the same request.
- A failure stores nothing; the sheet offers to try again, except when the page
  has too little text.
- Off when `SUMMARY_API_URL` is not set, and on web (it cannot read pages).

## Daily topics

Asked for by the owner: at the end of the day, one notification with the links
saved that day grouped by topic (AI, Travel, ...), each with a short summary.

- 20:00 local time (`--dart-define=DIGEST_TIME=HH:mm`), for links saved since
  the previous 20:00. No links, no notification.
- One Sarvam request for the whole day (`/digest`), from titles, page
  descriptions and any summary already made. Pages are not read again.
- The app keeps the day's links in `DigestStore` and schedules one WorkManager
  job; the job asks the Worker and shows a local notification. No server, so
  Firebase stays on the free plan and guests get it too. A push from a server
  was rejected: it needs Cloud Functions and every guest's links on a server.
- Battery saver holds back background jobs (seen on the owner's phone), so an
  alarm three minutes later shows a plain notification with the titles if the
  job has not run. Tapping it groups the links then.
- If the service cannot be reached, links are grouped by their tags.
- Tapping the notification opens the topics with their links.
- Android only for now. Android may deliver a few minutes late to save battery.

## Left for later

Reminders, audio, voice questions, and tying the limit to a signed-in user.

`firebase/firestore.rules` gained the two fields: deploy the rules before
signed-in users get this version, or their summary writes are refused.
