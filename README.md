# Workouts

A workout tracker for iPhone that works entirely offline. Plan your days, start a workout, and see what you did last
time in gray while you enter today's sets. Free, open source, no accounts, no ads.

Exercise data by RepDB ([repdb.co](https://repdb.co)).

## What leaves your phone

Nothing, unless you set up the Coach.

- There is no account, no analytics, no crash reporting and no remote configuration.
- The Coach is off until you enter your own API key for Anthropic, OpenAI, Google or DeepSeek. You can add a key for each
  and switch between all of their models. The app asks a provider which models your key can use. When the Coach writes or
  answers, only the provider of the model you picked gets a summary of your last four weeks of training and the chat you
  are asking in. All of this happens only from the Coach's tab and its settings.
- Your body weight is sent along only if you turn that on under Profile > Coach. Your name and photo are never sent.
- The keys are kept in the iPhone's Keychain, your chats in the app. Neither is part of the data export.
- Workouts go to Apple Health only if you turn that on in Profile.

## Build it

You need Xcode 27.3 or later and an iPhone or simulator with iOS 26 or later.

1. Get the exercise data. It is not in this repository, because its license does not allow passing it on as a dataset.

   ```bash
   scripts/fetch-data.sh
   ```

   This clones RepDB's free dataset into `Vendor/`, which git ignores. Without it, the build stops and says so. If you
   have RepDB's preview pack, pass its path: `scripts/fetch-data.sh path/to/repdb-preview.zip`. Its art goes into Debug
   builds only.

2. To run on a device, copy `Config/Local.xcconfig.example` to `Config/Local.xcconfig` and put your Apple team ID in it.
   You may also need a bundle identifier of your own.

3. Open `Workouts.xcodeproj` and run the Workouts scheme. The first time, Xcode asks you to trust a macro from the
   AnyLanguageModel package: choose Trust & Enable.

To build and run the unit tests from the command line:

```bash
scripts/test.sh
```

It uses an iPhone 18 Pro simulator. Set `SIMULATOR` to use another.

## Find your way around

| Folder | What is in it |
|---|---|
| `Workouts/Core` | The rules, as plain Swift with no storage or screens: exercise types, grays, volume, streak, rest, insights |
| `Workouts/Data` | SwiftData models, the exercise catalog, the running session, saved chats, export |
| `Workouts/Media` | The only place that knows about artwork. `ExerciseMedia` picks the best source there is |
| `Workouts/Services` | Apple Health, notifications, the Live Activity, the Coach's providers, the Keychain |
| `Workouts/Screens` | One folder per part of the app |
| `Workouts/Resources/ExerciseOverrides.json` | Our own corrections where the dataset's flags do not say how an exercise is logged |
| `WorkoutsWidget` | The Live Activity and the Dynamic Island |
| `Workouts/Debug` | Sample data for screenshots. Debug builds only |

To ship different art, write an `ArtPack` and add it to `ExerciseMedia.bundled`. No screen has to change.

Debug builds have a "Sample data" row at the bottom of Profile. It swaps your log for a year of training, a first week or
nothing at all, and back. Each sample has its own store, so your log is never touched. The Coach keeps using your keys.

To picture a single screen, use launch arguments instead, for example `-demo today -tab progress`.
`Workouts/Debug/DebugLaunch.swift` lists them. Sample data lives in memory and never touches your own log.

## Licenses

The source code is © Abdeen Industries under the [Mozilla Public License 2.0](LICENSE).

The exercise data and its pictures belong to RepDB and come under RepDB's own license. The Coach talks to its providers
through [AnyLanguageModel](https://github.com/huggingface/AnyLanguageModel) by Hugging Face (Apache 2.0). The app lists
every package it contains, with its license, under Profile > Source and licenses.
