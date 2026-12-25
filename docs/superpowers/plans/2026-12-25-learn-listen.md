# Learn, stage 1 (Listen) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Tapping **Learn** on a link explains it aloud in simple words, with the words on screen.

**Architecture:** The Worker writes a lesson as signed parts and turns one signed part into MP3. The app keeps lessons and audio in files and plays them part by part, making speech at most two parts ahead. The screen is a view of one controller, which sees the player, service and store only through interfaces.

**Tech Stack:** Cloudflare Worker, Sarvam (`sarvam-105b`, `bulbul:v3`), Gemini transcripts, Flutter, Riverpod, just_audio + just_audio_background, path_provider.

**Spec:** docs/superpowers/specs/2026-12-25-learn-design.md

## Global Constraints

- Nothing is written or spoken before the user taps Learn.
- Lessons use simple words; no facts that are not in the source; numbers stay.
- Hindi and English are equals. First language: Hindi if the phone is in Hindi, else English; then the last choice.
- Lessons and audio stay on the phone, at most 200 MB of audio, oldest removed first; deleted with the link.
- Works for guests. Android only; hidden on web. The Worker stores nothing.
- Speeds 1x, 1.25x, 1.5x. First sound within 15 s (article) or 25 s (video).

## Review Focus

1. Speech for a part fails midway: the text stays, playback stops there, Try again continues from that part.
2. The user leaves or switches language while speech is being made: no late sound.
3. A saved lesson opened offline plays; an unsaved part says it needs internet.
4. The model returns one huge paragraph or junk: parts are split, never sent too long to speech.
5. A backup model that misreads transcripts (seen: wrong fertiliser doses): only models checked against each other are used.

## Tasks

### Task 1: Worker `/lesson` and `/speak`

**Files:** create `worker/src/lesson.js`, `worker/src/speak.js`; modify `app.js`, `video.js`, `wrangler.toml`, `README.md`; test `worker/test/worker.test.js`. `/summarize` stays until the app no longer calls it (Task 5).

**Produces:**
- `POST /lesson {title, text|video, lang: 'en'|'hi'}` -> `{parts: [{text, sig}], tags, source}`; `source` is the video notes, null for a page.
- `POST /speak {text, lang, sig}` -> `audio/mpeg`; 403 `bad_signature`.
- `sig` = HMAC-SHA256 over `lang\ntext`, keyed from `SARVAM_API_KEY`.

- [ ] Tests: asks for plain paragraphs; splits a paragraph over 600 characters at sentence ends (`.`, `?`, `!`, `।`); reads `TAGS:`; `NONE` -> 422; one part from a long source is asked for once more; notes returned as `source`; bad `lang` -> 400; `/speak` refuses changed text, language or signature without calling Sarvam; returns the bytes.
- [ ] Implement, run `npm test`, try with real links, commit.

### Task 2: Domain and service client

**Files:** create `packages/bookmarks_domain/lib/src/lesson.dart`, `packages/metadata/lib/src/worker_lesson_service.dart`; add `FakeLessonService`, `InMemoryLessonStore` to `bookmarks_domain/testing.dart`; tests beside each.

**Produces:**
- `enum LessonLanguage { en, hi }`
- `LessonPart({text, signature})`, `Lesson({language, parts, tags, source})` with `toJson`/`fromJson`
- `LessonService.write(Bookmark, LessonLanguage) -> Future<Result<Lesson>>`, `.speak(LessonPart, LessonLanguage) -> Future<Result<Uint8List>>`
- `LessonStore`: `lesson`, `saveLesson`, `audio(id, lang, part) -> Future<String?>` (a path), `saveAudio -> Future<String>`, `place`/`savePlace` (`({int part, Duration position})`), `language`/`saveLanguage`, `delete(id)`

- [ ] Tests: page text and video id requests; status mapping as in the summary client; signature sent back unchanged.
- [ ] Implement, test, commit.

### Task 3: Files on the phone

**Files:** create `app/lib/lesson/file_lesson_store.dart`; test `app/test/lesson/file_lesson_store_test.dart`.

- [ ] Tests with a temp folder: round trip; damaged JSON reads as null; ids cannot leave the folder; over the cap the oldest audio goes and the text stays; delete removes all of one id only.
- [ ] Implement, test, commit.

### Task 4: Controller and screen

**Files:** create `packages/features_bookmarks/lib/src/lesson/lesson_player.dart` (interface), `lesson_controller.dart`, `lesson_screen.dart`; tests `lesson_controller_test.dart`, `lesson_screen_test.dart`.

**Produces:** `LessonPlayer`: `load(path, {title, start})`, `play`, `pause`, `seek`, `setSpeed`, `stop`, streams `positions`, `playing`, `finished`.

- [ ] Controller tests: starts when part 1 is ready; two parts ahead, no more; goes to the next part when one ends; waits when it is not ready; Review Focus 1, 2, 3; resumes the saved place; finishing marks the link read (not an archived one) and starts over next time; tags set only when there are none; language is remembered.
- [ ] Screen tests: words and current part, tap a part, speed, Hindi switch, waiting and failure texts.
- [ ] Implement, test, commit.

### Task 5: Wire it, remove summaries

**Files:** create `app/lib/lesson/just_audio_lesson_player.dart`; modify card (`Learn` button), list screen, providers, `bootstrap.dart`, `app_dependencies.dart`, `session_host.dart`, `MainActivity.kt`, `AndroidManifest.xml`; delete `summary_sheet.dart`, `summarize_bookmark.dart`, `worker_link_summarizer.dart`, `worker/src/summarize.js` and their tests.

- [ ] Stored summaries stay readable by the digest. Deleting a link deletes its lesson.
- [ ] All suites, analyze, web build, Android release build; commit.

### Task 6: On the phone

- [ ] One English article, one Hindi video, one page too short: time to first sound, screen off, offline replay.
- [ ] Check every number and name of one lesson against its source.
