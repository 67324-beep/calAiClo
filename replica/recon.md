# Recon map: Cal AI – Calorie Tracker (iOS)

Scope: the core loop only: onboarding → daily targets → photo of a meal → nutrition estimate → edit → log → daily dashboard and progress. Photo analysis runs **on-device** with CalorieK instead of a cloud model.
For: the user's own app (working name **Assiette**), built clean-room: no code, assets, copy or branding from Cal AI.
Date: 2026-11-30

## Sources

| # | source | URL | notes |
| --- | --- | --- | --- |
| 1 | App Store listing | https://apps.apple.com/us/app/cal-ai-calorie-tracker/id6480417616 | 4.8★ / 378K ratings, IAP list, "how to use" steps, reviews |
| 2 | Marketing site | https://www.calai.app/ | photo / barcode / label / text logging, steps, dark mode, family plan |
| 3 | FAQ | https://www.calai.app/faq | swipe to Calories screen, Apple Health link, PDF export, "~80% accurate" |
| 4 | Subscription page | https://www.calai.app/manage-subscription | web (Stripe) vs store subscriptions |
| 5 | CalorieK model card | https://huggingface.co/Dralkh/CalorieK | the on-device model replacing the cloud scan (MIT) |

Screenshots were not readable through the fetch tool; `replica/screens/` is empty. Add your own reference screenshots there (never shipped).

## Core loop

Snap a photo of a meal, get calories + protein / carbs / fat in seconds, adjust, and watch the daily "calories left" ring.

## Screens

| ID | screen | route / how to reach | purpose | key components | states seen |
| --- | --- | --- | --- | --- | --- |
| S01 | Welcome | first launch | pitch + start | hero, primary button | default |
| S02 | Onboarding questions | S01 → Start | sex, birth date, height, weight, activity, goal | option cards, wheel pickers, progress bar | per-step, invalid |
| S03 | Plan ready | end of S02 | daily kcal + macro targets | ring, macro chips | filled |
| S04 | Home dashboard | tab 1 | calories left, macros left, week strip, recent meals | week strip, calorie ring card, 3 macro cards, meal rows, FAB "+" | empty day, filled, over target |
| S05 | Add menu | FAB "+" | choose how to log | action sheet tiles (scan, gallery, manual) | default |
| S06 | Camera / gallery | S05 | capture or pick a photo | system camera, PhotosPicker | permission denied, cancelled |
| S07 | Analyzing | after S06 | on-device inference | photo, progress, status text | loading, error, model missing |
| S08 | Result / edit | after S07, or tap a meal | review estimate, edit values, save | photo header, name field, kcal card, P/C/F cards, weight, servings stepper, "estimate ±119 kcal" note | filled, edited, invalid input |
| S09 | Manual entry | S05 → Manual | log without photo | same form as S08 | empty, invalid |
| S10 | Progress | tab 2 | weight trend, calorie history | line chart, bar chart, log weight button | empty, filled |
| S11 | Settings / Profile | tab 3 | personal details, targets, model info | list rows, steppers | default |
| S12 | Model diagnostics | S11 → Model | load time, inference time, memory, last benchmark | stat rows, run benchmark button | not loaded, running, done, error |

Not rebuilt (out of the core loop): paywall, barcode, nutrition label OCR, text description, food database, exercise, steps, water, streaks, family plan, PDF export.

## Flows

```
F01 First launch to a plan
    S01 -> S02 (6 steps) -> S03 -> S04
    happy path clicks: ~9
    edge: implausible height/weight, under 13 years old, goal pace too aggressive

F02 Log a meal from a photo (the core loop)
    S04 -> S05 -> S06 -> S07 -> S08 -> S04
    happy path clicks: 4 (+, Scan, shutter, Save)
    edge: camera permission denied, model not bundled, non-food photo (model still answers: show the
          estimate disclaimer), very large photo, user edits values, user cancels

F03 Log a meal from the gallery
    S04 -> S05 -> S06 (PhotosPicker) -> S07 -> S08 -> S04

F04 Manual entry
    S04 -> S05 -> S09 -> S04

F05 Edit or delete a logged meal
    S04 -> S08 (edit / delete)

F06 Log body weight and see the trend
    S10 -> log weight -> S10

F07 Benchmark the model on device
    S11 -> S12 -> Run benchmark
```

## Components

| component | variants | states | used on |
| --- | --- | --- | --- |
| PrimaryButton | filled (black/white inverted in dark), secondary | default, pressed, disabled, loading | S01–S03, S08, S09 |
| OptionCard | single choice | default, selected | S02 |
| WeekStrip | 7 days | today, selected, past with log | S04 |
| CalorieRingCard | remaining / over | empty, partial, over | S04, S03 |
| MacroCard | protein, carbs, fat | remaining / over | S04, S03 |
| MealRow | with photo, without photo | default, pressed | S04 |
| NutrientField | kcal, g | default, editing, invalid | S08, S09 |
| AddMenuTile | scan, gallery, manual | default, pressed | S05 |
| FAB | + | default, pressed | S04 |
| Chart | line (weight), bar (kcal) | empty, filled | S10 |
| EstimateBadge | ±kcal | default | S08 |

## Inferred data model

```
UserProfile  sex, birthDate, heightCm, weightKg, activityLevel, goal (lose|maintain|gain),
             targetCalories, targetProtein, targetCarbs, targetFat, onboarded
             evidence: App Store "answer lifestyle questions to build your plan"  confidence: high

Meal         id, createdAt, name, photo (jpeg data), calories, weightGrams, proteinGrams, carbsGrams,
             fatGrams, servings, source (photo|manual), modelEstimate (original 5 values, kept for audit),
             edited (bool)
             evidence: marketing site "calories, protein, carbs, and fat"; reviews mention editing macros
             confidence: high (modelEstimate/edited are our own addition)

WeightEntry  id, date, weightKg
             evidence: guess (weight progress is standard in the category)  confidence: guess
```

Relationships: UserProfile 1 (singleton) ; Meal n (by day) ; WeightEntry n.

## Feature matrix

See `features.csv`. Must: 14, should: 6, could: 4, skip: 7.

## Out of scope (cannot or should not be cloned)

- Cal AI's name, logo, mascot, screenshots, copy and its cloud vision model.
- Depth-sensor volume estimation (proprietary pipeline; CalorieK is a single-image regressor).
- Ingredient / dish identification: CalorieK does not name dishes or list ingredients (needs another model).
- Food database, barcode lookup (licensed data), Apple Health sync, family plan, payments (later phases).

## Size

Screens 12, flows 7, entities 3. Hard parts: (1) faithful PyTorch → Core ML conversion with exact SigLIP preprocessing, (2) running a 93.7M-param ViT on device fast and within memory, (3) honest UX around an estimate (±119 kcal 90% interval, under-prediction above ~500 kcal). Size: **M**.
