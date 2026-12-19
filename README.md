<p align="center"><img src="docs/icon.png" width="104" alt=""></p>

<h1 align="center">Workouts</h1>

<p align="center">
  A workout tracker for iPhone that works offline.<br>
  Last time's numbers wait in gray. Beat them.
</p>

<p align="center">
  <img src="docs/workout.png" width="24%" alt="A running workout: one set entered in white, the next two in gray from last time, and the rest timer">
  <img src="docs/summary.png" width="24%" alt="A finished workout: its time, its sets, the weight lifted and four new bests">
  <img src="docs/progress.png" width="24%" alt="Progress: this week's totals, the month, and a line for each exercise">
  <img src="docs/coach.png" width="24%" alt="The Coach: a review of the week, two suggestions, and a field to ask about them">
</p>

## In the gym

**Last time, in gray.** Every set shows what you did last time. A number counts once you enter it.

**Counted the right way.** More than 700 exercises, each with the fields it needs: weight per hand, reps per side, a held
time, a distance, a treadmill's incline.

**Rest that starts itself.** Enter a set and the timer runs. Each exercise keeps its own length.

**From the Lock Screen.** Log the next set or skip the rest without opening the app.

<p align="center"><img src="docs/lock-screen.png" width="420" alt="The Live Activity on the Lock Screen, with buttons to log 60 × 9 and to skip the rest"></p>

## Between sessions

**Plan ahead.** Build a workout once and put it on any day. Rest days count toward your streak.

**Progress you can read.** Your week, your month, and a line for every exercise.

**A coach, if you want one.** Add a key for Anthropic, OpenAI, Google or DeepSeek and pick any of their models. It reviews
your week, and you can ask about it right there.

**Yours to take.** Export everything as one JSON file, or send workouts to Apple Health.

## What leaves your phone

Nothing, until you add an API key for the Coach. There is no account, no ads, no analytics and no crash reporting.

| What | Where it goes | When |
|---|---|---|
| A summary of your last four weeks, and the open chat | The provider of the model you picked | The Coach writes or answers |
| Your body weight | The same provider | Only if you turn it on |
| Your API key | Its own provider. It is stored in the Keychain | With each of those requests, and to list the models |

Your name, your photo and your older chats are never sent.

## Build it

You need Xcode 27.3 and an iPhone or simulator with iOS 26.

```bash
git clone https://github.com/abdeen-labs/workouts.git
cd workouts
scripts/fetch-data.sh
open Workouts.xcodeproj
```

- The script downloads the exercises from RepDB, whose license does not allow a copy in this repository.
- Xcode asks about a macro from the AnyLanguageModel package. Choose Trust & Enable.
- To run on your iPhone, copy `Config/Local.xcconfig.example` to `Config/Local.xcconfig` and enter your Apple team ID.
- Debug builds come with a year of sample training, under Profile > Sample data.

How the code is laid out, its rules and its tests are in [AGENTS.md](AGENTS.md).

## License

[Mozilla Public License 2.0](LICENSE), © Abdeen Industries.

Exercise data by RepDB ([repdb.co](https://repdb.co)), under its own license. The Coach talks to its providers through
[AnyLanguageModel](https://github.com/huggingface/AnyLanguageModel) by Hugging Face, Apache 2.0.
