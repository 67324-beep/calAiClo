# Components — Assiette

Tokens: `tokens.json` (light), `tokens.dark.json` (dark), mirrored in `App/Sources/DesignSystem/Tokens.swift`.
Contrast: 28 pairs checked, 0 AA failures. Fonts: SF Pro / SF Pro Rounded (system). Icons: SF Symbols. No assets from the original.

```
PrimaryButton     .buttonStyle(.primary)  capsule 54pt, bg accent, text onAccent, headline
                  states default, pressed (0.98 scale), disabled (35 % opacity)   used on S01–S03, S07, S08, S09
SecondaryButton   .buttonStyle(.secondary) capsule, bg surface                    used on S07 error
OptionCard        64pt min, radius md, selected = accent fill + .isSelected trait  used on S02
WeekStrip         7 days + prev/next week; selected filled, logged solid ring, empty dashed, future disabled   S04
CalorieRingCard   display number left / over (danger), ring 10pt                   S04
MacroCard         grams left / over, ring 6pt in macro colour, icon              S04, S03
MealRow           72pt thumbnail, name, time, kcal, "estimé" tag, P/G/L chips      S04
NumberField       decimal pad, accepts "," and ".", invalid = danger border, never writes a bad value   S08, S09
EstimateBanner    "Estimation CalorieK", ±interval, edited tag, reset to estimate  S08
FAB               64pt circle accent, VoiceOver "Ajouter un repas"                 S04
AddMealMenu       3 tiles (Scanner, Galerie, Saisie), sheet 250pt                  S05
ProgressRing      track ringTrack, round caps, animated                            S03, S04
Charts            line (weight), bars + dashed target rule (calories)              S10
```
