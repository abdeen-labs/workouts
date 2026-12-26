# Working on Workouts

A native iPhone app in Swift and SwiftUI, with SwiftData for storage. iOS 26, portrait and dark only. One package:
AnyLanguageModel, for the Coach.

## Commands

| Command | What it does |
|---|---|
| `scripts/fetch-data.sh` | Puts RepDB's free dataset into `Vendor/`. Needed once, the build stops without it |
| `scripts/fetch-data.sh path/to/repdb-preview.zip` | Also unpacks the preview art, for Debug builds |
| `scripts/test.sh` | Builds the app and runs all tests. Set `SIMULATOR` to a name to use another simulator than iPhone 18 Pro |

Run the tests before every commit. After changing a screen, look at it, also at a large text size.

## Layout

| Folder | What is in it |
|---|---|
| `Workouts/Core` | The rules as plain Swift, with no storage and no screens: exercise types, supersets, grays, volume, sets per muscle, rest, insights, trophies and XP, reading other apps' exports |
| `Workouts/Data` | SwiftData models, the library, the running workout, export and import |
| `Workouts/Services` | Apple Health, notifications, the Live Activity, what the widgets show, the Coach's providers, the Keychain |
| `Workouts/Media` | The only place that knows about artwork. `ExerciseMedia` picks the best source there is |
| `Workouts/App` | `AppModel`, `Coach` and `Settings`: the state the screens read. `CoachActions`: what the Coach may do in a chat. `Shortcuts`: the same for Shortcuts and Siri |
| `Workouts/Screens` | One folder or file per part of the app |
| `Workouts/Design` | Type, buttons, rows, gestures |
| `MuscleHeatmap` | The bodies and their muscle layers, in our own art. `BodyMapKit` draws them |
| `Workouts/Debug` | Sample data. Debug builds only |
| `Workouts/Resources/ExerciseOverrides.json` | Corrections where the dataset does not say how an exercise is logged, and other names for the search |
| `Workouts/Resources/OwnExercises.json` | Exercises the dataset does not have, in its format and in our own words |
| `Workouts/Resources/Trophies` | A picture of every statue in every material. See Trophies below |
| `Shared` | What the app and its widgets both need: colors, days, the streak, the Live Activity, `WidgetSnapshot` |
| `WorkoutsWidget` | The Live Activity and the widgets for the Home and Lock Screen |

`project.xcproj` is Xcode's JSON project format. Never add a `project.pbxproj`. Folders are read from disk, so a new file
belongs to its target as soon as it exists. File names must be unique within a target.

## Product rules

These win over convenience. If one seems wrong, ask.

1. The app works offline. The only requests it makes are the Coach's, to the provider the user chose, with the user's own
   key: from the Coach tab, its settings, and a new workout made from a list. Screenshots are read on the phone, and only
   their text is sent. No accounts, analytics, crash reporting or remote configuration.
2. It is free: no purchases, no ads.
3. Few things on screen. A new control needs a reason to be on a main surface.
4. A set exists only if the user entered it. Gray numbers are placeholders: never saved, counted or exported.
5. A day that has ended cannot change, except to correct a number in a set that was entered, or to delete a whole workout.
6. In a chat, the Coach does what it is asked right away, with Undo. What cannot be undone, deleting a workout or correcting a
   logged number, waits for a tap on the question in the chat. A typed yes is not enough, because the model could misread it.
7. Whatever the Coach can do, the user can do in the app too, because the Coach is a shortcut and never the only way. A new Coach tool needs its
   place on a screen first.

## Flow

- Everything about training is on Today: the day that is picked, what is planned or done on it, and below it the user's workouts. On today
  their button starts one, on a later day it adds it, so that nobody has to plan a workout before they can start it.
- A tap on a workout shows what is in it, and never opens the editor, because most taps are to look or to start. Edit is on its page.
- In a running workout, the button at the bottom always does the next thing. `WorkoutController.step` says what that is. It never moves and
  nothing else gets a wide button there, because it is pressed without looking.
- Profile is the home of what was earned: the level, streaks, the goals of the week and the trophies. Progress has the training itself, so that each
  thing has one place. Settings are behind the gear in Profile.
- What can be done with something is behind the three dots next to it, `MoreMenu`, or behind a set's number. Never put an action behind a long
  press alone, because nobody finds it there.

## Look and words

- Colors come from `Palette`, sizes from `Metric`, text from `.type(size, weight)`, which follows Dynamic Type.
- Orange marks what the user did or is doing, and nothing else. Primary buttons are white. Trophies are the exception: they have the color of
  their material.
- Red is for the button behind a swipe, `swipeToDelete`, which every list uses. What cannot be brought back asks there too, not in a
  pop-up. The other places are the end of a past workout's sheet, which is no row to swipe, and the Coach's question before it deletes a workout.
- What can be felt comes from `Haptic`, one per event, through `.haptic(…)`. Buttons that only open something stay silent, except wide ones.
- No chips, no gradients, no cards inside cards. Touch targets are at least 44 points, and every control has a VoiceOver
  label.
- American English, through the string catalogs. Texts in `Workouts/Debug` are plain strings, so they are not translated.
- No text that explains what the reader already knows.
- Add only what was asked for, because features for their own sake clutter the app. That something is missing is no reason to build it. Suggest it.
- When something that was reported turns out not to be a bug, explain it and leave the screen as it is, because an addition nobody asked for is unwelcome
  even when it is meant to help. Suggest it instead of building it.
- The workout reminder sounds like a training partner: "Upper Body today", never a count of exercises. Nobody thinks of their workout
  that way.
- The Coach shows instead of telling: what it did is a card in `ChangeCards`, and its words are one or two short sentences that do
  not repeat the card. Long answers are hard to read between sets.

## Code

- Talk to AI providers through AnyLanguageModel. Only the list of models is fetched directly. Model names are never
  hard-coded.
- API keys live in the Keychain and nowhere else. Do not log them.
- What a model asks for is a `CoachRequest` and goes through `CoachActions`, never straight to the library. It checks everything,
  and its reply tells the model what happened or what to fix.
- Never send the dataset's exercise instructions to a provider. RepDB's licenses do not allow passing them on.
- Do not read a SwiftData model after it was deleted: rows on their way out still redraw. Copy what they show into values,
  as `ChatRow` and `WorkoutCard` do.
- Time comes from the `now` that is passed in, not from `Date()`.
- A list of exercises is an `ExerciseList`, which knows the supersets. A plain list of IDs loses them.
- Count with `workingSets`, which leaves out warm-ups. `enteredSets` has them too.
- Nutrition shows only when Apple Health has some from the last 7 days: an empty section would nag people who do not log meals.
- What comes from Apple Health goes to the Coach's provider only behind a switch of its own that starts off, apart from the one that
  shows it in the app, because sharing it is a separate decision.
- AirPods and other monitors measure the heart rate only while an `HKWorkoutSession` runs, so `HeartMonitor` runs one along with the workout.
  Its workout is the one that is saved: `HealthWriter` adds what was logged and finishes it, because Apple Health ties what was measured to it.
- Calories are estimated only when none were measured, because Apple Health would count both.
- Track heart rate also asks to write the heart rate and calories. A correction replaces the workout in Apple Health, and without that permission
  the new one would lose what was measured, so then Apple Health keeps the old one.
- Do not add `workout-processing` to the iPhone app's background modes: App Store Connect rejects it there, and the session keeps the app running without it.
- A `BodyMap` is there in the first frame, because one that fills in later looks like a download. `BodyMapPictures` draws those on the main screens
  ahead. A new place for one belongs in its `maps`.
- Widgets cannot open the log. `WidgetWriter` puts a `WidgetSnapshot` and its pictures into the app group whenever something changes. The
  log itself stays out of the app group: SwiftData would move it there on its own, which `Store.configuration` prevents.
- Reminders are worked out, never stored: `Reminder.upcoming` reads them from the log and the plans, and `ReminderWriter` hands them to iOS
  again whenever those change. A reminder that is no longer true must not appear.
- Trophies, XP, the level and the goals of the week are worked out, never stored: `Rewards` reads them from the log, so a corrected number corrects them too. A trophy
  belongs to the unit a set was entered in, because picking other units must not take one away.
- The goals of a week, `WeekGoal`, ask for a usual week of the last four and never for more than five days, because goals that keep growing push
  people to skip their rest days. They are what pays off within days, since trophies take months.
- A trophy is one `Statue` for each goal, and a `TrophyMaterial` that gets better with each step, from copper to opal. `Rewards.collection` has the
  one each goal has got to, `Rewards.ladder` all of them.
- Trophies are for a kind of lift, a `Lift`, and never for one exercise: every row counts for Rows. An exercise is a `Lift` only if the statue shows
  it, because a trophy with another lift on it looks like a mistake. A leg press is none, and counts for its muscle group and its equipment.
- Every exercise that counts for a lift counts for its most weight in one set too, whatever it is done with, because nobody expects a dumbbell
  bench press to be left out. Two dumbbells are one weight, as in the volume, so that they compare with a bar. A carry goes by one hand, and pull-ups
  and dips by what was added to the body.
- Every goal has ten trophies, one in each material, and `Steps` has the numbers. They are paced in months of training for the first ones and years for
  the last, and so is `Level`, because a trophy that a few workouts earn is worth nothing. Weights depend on the lift.
- The volume that trophies are given for leaves out the body's own weight, unlike the weight lifted elsewhere in the app. It is only known from Apple
  Health, and turning that off must not take a trophy away.
- Sets of a bodyweight exercise are compared with one body weight for all of them, not that of their day. Otherwise losing weight would undo a
  best. Without Apple Health it is `Headline.usualBodyKg`, which puts sets in order and must not be shown.
- Files that are imported are not trusted. `ExportFile.checked` drops what nobody could have logged.

## Tests and the user's data

Tests and demos run inside the real app, with the same container and the same Keychain as whoever uses it on that simulator.

- `AppModel`, `Settings` and `KeyStore` take their storage as arguments and have no defaults. Keep it that way.
- A test runs code and checks what comes of it. Do not test that a text is there or that a constant or a table has the value it was given, because such a
  test fails only when somebody changes it on purpose.
- In tests, use `World` and `World.app()`. Never use `KeyStore.app`.
- `Coach.init` removes the keys of providers that its settings do not list. With the wrong settings, that deletes real keys.
- The log is in `Workouts.store`. A `default.store` next to it is the log of version 1.4 from the App Store, which a later
  version will import. Never open, move or delete it.

## Looking at a screen

Profile > Settings > Sample data swaps the log for a year of training, a first week or nothing, and back. Each has a store of its own.

For one screen, use launch arguments. That data stays in memory.

```bash
xcrun simctl launch booted com.abdeen.workouts -demo today -tab coach -chats 5
```

| Argument | Values |
|---|---|
| `-demo` | `today`, `empty` |
| `-tab` | `today`, `progress`, `coach`, `profile` |
| `-exercise` | An exercise's ID opens its history in Progress, `past` the past workouts, `muscles` the sets per muscle, `nutrition` the meals, `trophies` all trophies, `lifts`, `regions` and `equipment` the trophies of those, `squat:weight`, `chest:volume` or `training:streak` one trophy in every material |
| `-weight`, `-nutrition` | Stand in for Apple Health: a weight in kg, and how many days have meals |
| `-heart` | Stands in for a heart rate monitor: about how fast the heart beats, in the running workout and in past ones |
| `-live` | A running workout: `weighted`, `paused`, `over`, `bodyweight`, `hold`, `carry`, `warmup`, `superset`, `summary` |
| `-show`, `-page` | One sheet. `-show settings` with `-page` opens one page of Settings, and `-file` with a path opens that file on the page `import` |
| `-art none` | The app without the preview art, as in Release builds |

`Workouts/Debug/DebugLaunch.swift` has the rest.

Pictures of the app in `docs/` use `-demo today -art none` and the same status bar, so that they match: 09:41, full signal, and a
full battery that is not charging. Set all of it in one command, because setting one part resets the others.

```bash
xcrun simctl status_bar booted override --time 09:41 --dataNetwork wifi --wifiMode active --wifiBars 3 --cellularMode active --cellularBars 4 --batteryState discharging --batteryLevel 100
```

The simulator makes up a heart rate of its own while a workout session runs, so Track heart rate can be tried there without AirPods. The first
session on a simulator opens the Settings app once. iOS does that, not the app.

There is no stand-in for the Coach. Everywhere in the app it is the real one, with the key and the model saved on that
simulator, because made-up answers hide what a real model gets wrong. Opening its tab can request a review.

## Exercise data and art

- `Vendor/` stays out of the repository. RepDB's licenses do not allow passing its data on.
- Never bundle anything from the dataset's `premium-samples/`.
- The preview art is for development. It stays out of Release builds and out of pictures in this repository.
- None of RepDB's pictures may be used as input for image models.
- `MuscleHeatmap/` is copied into the app as a folder, because the same file names exist for both figures and both sides. Never
  flatten it, and never crop, mirror or resize a single picture: they only line up as they are.
- A muscle name in the exercise data that the heatmap does not know stays dark, and `CatalogTests` fails. Ask which layer it
  belongs to, then add it to `BodyMapKit.standIns`.
- Before a release, the credits need the public link to the heatmap's editable source, because its license asks for it. Ask
  for the link, never make one up.
- To ship other exercise art, write an `ArtPack` and add it to `ExerciseMedia.bundled`. No screen has to change.

## Trophies

OpenAI's image model draws each statue alone on a transparent ground, and `place.py` puts it on our own plinth. They are 2D illustrations and must
not look like 3D renders.

```bash
python3.13 -m venv scripts/trophies/.venv
scripts/trophies/.venv/bin/python -m pip install -r scripts/trophies/requirements.txt
scripts/trophies/.venv/bin/python scripts/trophies/draw.py change squat "The bar is lower on the back."
scripts/trophies/.venv/bin/python scripts/trophies/draw.py materials squat build/trophies/tries/squat-2.png
scripts/trophies/.venv/bin/python scripts/trophies/place.py squat
```

- `draw.py` costs money and needs the user's `OPENAI_API_KEY`, so the user runs it. `--dry` shows what it would send.
- The drawings are in `build/trophies/drawings`, which is not in the repository. Keep them: `place.py` needs them, and a statue cannot be drawn the
  same way twice.
- A statue is drawn in emerald first, and the other nine materials are made from that drawing, because its pose and outline must be the same in all
  ten.
- New or redrawn art is chosen by the user before it goes into the app, next to the picture it would replace.
- A figure's chest is flat and squared, and no highlight on it is round, because two round, shiny shapes on a chest read as breasts.
- A new statue needs a case in `Statue` with the name that its pictures have, and `TrophyTests` checks that they exist. `Statue.height` is how much
  of the picture it takes up, which `place.py` prints.
- Every plinth is in the same place in its picture, so that trophies next to each other stand on one line. Nothing is written on it: the words are
  under the picture.

## Commits

A commit message says what changed for the person using the app. Do not push unless asked.
