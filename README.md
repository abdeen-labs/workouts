<p align="center"><img src="docs/icon.png" width="104" alt=""></p>

<h1 align="center">Workouts</h1>

<p align="center">
  An offline workout tracker for iPhone.
</p>

<p align="center">
  <img src="docs/workout.png" width="19%" alt="Active workout screen showing one logged set, two sets from last time as gray placeholders, the rest timer, and the button that logs the next set">
  <img src="docs/summary.png" width="19%" alt="Workout summary with the level in a ring, the XP earned, the streak, duration, total sets, weight lifted, the goals of the week, and new bests">
  <img src="docs/profile.png" width="19%" alt="Profile with the level around the photo, streaks, the goals of the week, and the next trophies">
  <img src="docs/progress.png" width="19%" alt="Progress screen with weekly totals, a body map of the muscles trained this week, and a monthly calendar">
  <img src="docs/coach.png" width="19%" alt="Coach chat where a request for a push day became a new workout, planned for Saturday, with a body map and an Undo button">
</p>

## Features

- Shows your previous sets in gray as placeholders while you train. Sets are only saved and counted once you enter them.
- Has one main button during a workout that always does the next thing: log the set with last time's numbers, start or stop a timer, go to the next exercise, or finish.
- Starts any of your workouts in one tap, planned or not.
- Includes over 700 exercises with fields tailored to each movement, including weight per hand, reps per side, timed holds, distance, and treadmill incline.
- Lets you add your own exercises when one is missing.
- Supports supersets, which take turns set by set, and warm-up sets, which do not count toward totals or bests.
- Starts a rest timer automatically after you log a set, remembering a separate rest duration for each exercise.
- Supports Lock Screen and Dynamic Island Live Activities so you can log the next set or skip rest without opening the app.
- Has widgets for the Home and Lock Screen with today's workout and your streak.
- Works with Shortcuts and Siri to start a workout, log the next set, or skip rest.
- Lets you build reusable workouts, schedule them on any day, and mark rest days without breaking your streak.
- Can remind you of a planned workout, and of your streak on a day that would end it, at times you choose.
- Lists every past workout, where you can still correct a number.
- Tracks weekly totals, sets per muscle, monthly consistency, and per-exercise progress with an estimated one-rep max.
- Sets three goals each week from what you usually do: days to train, sets to do, and muscle groups to cover. Each one gives XP.
- Shows what a workout earned as soon as you finish it, and your level, streaks, goals, and trophies in Profile.
- Gives XP, levels, and trophies for the weight, reps, and sets of each kind of lift, the volume of each muscle group, and what you do with barbells, dumbbells, and other equipment, all worked out from your log. Each trophy is a statue that starts in copper and moves up through iron, gold, and diamond to opal.
- Turns a pasted list or a screenshot into workouts you can check before saving, if you add an API key.
- Offers an optional AI Coach if you add an API key from Anthropic, OpenAI, Google, or DeepSeek. You can pick any available model for weekly reviews and chats, or turn the Coach off to remove its tab.
- Lets you ask the Coach to create, change, plan, or start workouts, set rest times, and look up past training. Its changes can be undone, and it deletes a workout or corrects a logged number only after you confirm.
- Imports your history from Strong and Hevy.
- Exports everything as JSON, which it can import again, and can optionally save finished workouts to Apple Health.
- Can read your body weight from Apple Health, so pull-ups, dips, and other bodyweight exercises count it in the weight lifted.
- Can track your heart rate during a workout with AirPods Pro 3 or another heart rate monitor connected to your iPhone, and saves it with the workout.
- Can show your calories and macros from the last 7 days in Progress, if Apple Health has any. You can turn this off.

<p align="center"><img src="docs/lock-screen.png" width="420" alt="Lock Screen Live Activity with buttons to log 9 × 60 or skip rest"></p>

## Privacy

Workouts runs offline and does not include accounts, ads, analytics, or crash reporting. No network requests are made unless you add an API key for the Coach.

When you use the Coach, only the following data is sent:

| Data | Sent to | When |
|---|---|---|
| A summary of your last 4 weeks of training | The provider for your selected model | When generating a weekly review or replying to a message |
| The current chat, your saved and planned workouts, your own exercises, and any older training or exercise details the Coach looks up to answer | The same provider | When replying to a message |
| A list you type or paste, the text of your screenshots, and the names of the app's exercises | The same provider | When you make a workout from a list or screenshot |
| Your body weight (from Apple Health) | The same provider | Only if you turn on "Send body weight" |
| Your calories and macros from the last 7 days (from Apple Health) | The same provider | Only if you turn on "Send nutrition" |
| Your API key (stored in the iOS Keychain) | That provider only | With Coach requests and when listing available models |

Your name, profile photo, screenshots, heart rate, and other chats are never sent.

## Building from source

Requires Xcode 27.3 and an iPhone or simulator running iOS 26.

```bash
git clone https://github.com/abdeen-labs/workouts.git
cd workouts
scripts/fetch-data.sh
open Workouts.xcodeproj
```

- `scripts/fetch-data.sh` downloads the exercise dataset from RepDB, which cannot be redistributed in this repository.
- When Xcode asks about the macro from AnyLanguageModel, choose Trust & Enable.
- To run on your iPhone, copy `Config/Local.xcconfig.example` to `Config/Local.xcconfig` and add your Apple team ID.
- Debug builds include sample logs under Profile > Settings > Sample data.

See [AGENTS.md](AGENTS.md) for project layout, architecture notes, and testing instructions.

## License

Licensed under the [Mozilla Public License 2.0](LICENSE), © Abdeen Industries.

The [muscle heatmap](MuscleHeatmap) is © 2026 Abdeen Industries, under the same license.

Exercise data is provided by RepDB ([repdb.co](https://repdb.co)) under its own license. Coach provider support uses [AnyLanguageModel](https://github.com/huggingface/AnyLanguageModel) by Hugging Face (Apache 2.0).
