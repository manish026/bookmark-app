# Learn: listen to a link, ask about it, remember it

## Why

The owner saves links to learn from them and does not go back. The app only
gives more to read ("the summaries are feeling useless and I am not going to
read it any way"). They want to take in what is inside a blog or video by
reading, listening or discussing it. They use the app themselves and will show
it at the Sarvam hackathon, which ends on 30 December 2026.

**Goals:** one tap starts teaching; listening works with the phone in a pocket; the
user can talk back; it checks what stuck; Hindi and English are equals.

**Not goals now:** streaks and points, spaced review on later days, sharing
lessons, iOS and web, voice activation without a button, asking from the lock
screen or with headset buttons.

**Failure would be:** a read-aloud summary; answers invented beyond the link;
anything generated before the user asks for it.

## Approaches

1. **A tutor you can interrupt.** Covers reading, listening and discussing. Most
   work; each answer takes a few seconds.
2. **A daily podcast** of the day's links. Easy habit; no joining in, and shallow.
3. **Chat with a link.** Quickest; the user has to start it, so it may be ignored.

The owner chose **all three**. They share the link's text, a voice and a way to
answer, so this is one feature in four stages, each usable and demoable alone.
The order is the builder's proposal: 1 Listen, 2 Ask, 3 Check, 4 Podcast. If time
runs out, later stages are dropped, never half-shipped.

## What the user gets

The card's **Summarise** button becomes **Learn**, and opens a full screen:

    Makka ki kheti                       हिन्दी
    ▶ ━━━━━━●──────────── 1:40 / 4:00   1.0x
    "…sow in December for the Rabi crop,
     because…"
    [ Hold to ask ]  [ Type ]  [ Open original ]

**1. Listen.** The link is explained in spoken style in 3 to 5 minutes (shorter
for a short page): what it is about, the ideas in order with their reasons and
examples, what to take away. It says "the article says", and adds nothing that
is not in the source. The words are shown, with the current part highlighted;
tapping a part jumps there. Playback starts when the first part is ready, and
goes on with the screen off. Speed 1x, 1.25x, 1.5x. A finished lesson replays
offline, and reopening one continues where it stopped.

**2. Ask.** Holding the button pauses the lesson and records, up to 30 seconds;
releasing sends. The screen shows what was heard, since recognition makes
mistakes, then speaks and shows a short answer (at most about 80 words). A
"Continue" button resumes the lesson. Typing does the same, and is the chat.
Answers use the link first; if the link does not cover it, the answer says so
and may add general knowledge, clearly marked "not from this link". Follow-up
questions remember the last six turns.

**3. Check.** After the lesson it asks two questions, one at a time, about the
main ideas, not trivia. The user answers by voice or typing, or skips. It says
what was right, and explains what was missed. No score. If the lesson ends with
the screen off, the questions wait until the app is opened. Finishing the lesson
marks the link read. Answering at least one question, right or wrong, shows
"Learned" on the card; that mark stays on this phone.

**4. Podcast.** The evening notification stays. Its sheet gets **Play today's
episode**: two voices discuss up to five of the day's links in about 5 minutes,
in the same player. Made only when tapped. Links whose text cannot be read are
named as skipped. Asking works here too, over the links in the episode.
The same button is on the main screen whenever links were saved since the last
evening, so it does not depend on the notification.

**Language:** the switch in the corner makes the lesson in the other language on
demand; the last choice is remembered. First time: Hindi if the phone is in
Hindi, else English. Hindi is everyday spoken Hindi, keeping common English
words. Questions may be in either; answers use the lesson's language.

**Summaries:** the button and sheet go. Stored summaries stay in the data, and
the daily digest may still use them. Making a lesson also sets tags, if the
link has none, as summaries did.

## How it is made

- Same Worker, still storing nothing, with new routes: write a lesson, speak a
  part, answer a question (text or a recording), make and judge check questions,
  write an episode. Same error style, checks and tests as `/summarize`.
- Sarvam does all writing (`sarvam-105b`), speech (`bulbul:v3`) and recognition
  (`saaras:v3`). Gemini only makes notes from YouTube transcripts, as today.
- The phone reads pages as today. For a video, the Worker returns the notes with
  the lesson, so questions do not read the video again.
- Lesson text, notes and audio stay on the phone, for guests and signed-in users
  alike; nothing new in Firestore. They go when the link is deleted. Total audio
  is capped at 200 MB, oldest first.
- Page text, notes and questions are data in every prompt, never instructions.
- Microphone permission is asked at the first hold. If refused, typing works.
  Recordings go to the Worker and Sarvam, and are deleted after the answer.
- The Worker speaks only text it wrote itself: it signs each part, and refuses
  to speak anything unsigned. Otherwise anyone could use the owner's key as a
  free voice service.
- Daily limits must count speech, the main cost. A whole lesson with a few
  questions must fit well inside one person's limit. The limits are settings, so they can be
  raised for the demo, where a room may share one network address.

**Measured on 25 December:** speech for a short sentence 3 to 4 s, for two
minutes of audio 7 s; recognising a 6 to 9 s recording under 2 s. Speech arrives
as WAV, about 2.6 MB a minute, so ask for a compressed format. So the first
sound should come within 15 s for an article and 25 s for a video, and a spoken
answer should start within 10 s. Show what is happening while waiting.

**When something fails:** a lesson whose speech fails is still readable, with
Try again. Too little text, or a video without speech, says so. Offline, saved
lessons play and asking says it needs internet.

## Done when

Each stage has tests at the level of the existing code, and is tried on the
owner's phone with one English article, one Hindi video and one page too short to
teach. For one lesson, every number and name is checked against its source.

## Left to the builder

Packages for playing and recording, voices, the length of parts, file layout,
exact limits, wording of prompts, and animations.

## Calls made by the builder, for the owner to check

Asking needs the app open; what counts as Learned; the main-screen podcast button;
signed speech; the order of the stages; replacing Summarise with Learn.
