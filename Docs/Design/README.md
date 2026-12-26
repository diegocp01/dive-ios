# Design

## One idea

A solid form crosses a waterline, and the half below it is displaced the way water refracts
what you put into it. At rest it is the "D" of Dive. When a session starts it becomes a
circle and responds to what is really happening.

[`Shared/DiveMark.swift`](../../Shared/DiveMark.swift) holds the proportions of the icon.
[`Shared/DiveForm.swift`](../../Shared/DiveForm.swift) holds the moving version. The app, the
Live Activity, the Control Center symbol and both icons are drawn from these two files.

## Icons

| Dive | Dark | Tinted | Dive Touch |
| --- | --- | --- | --- |
| <img src="Icon/Dive-Default.png" width="150" alt="Dive icon"> | <img src="Icon/Dive-Dark.png" width="150" alt="Dive icon, dark"> | <img src="Icon/Dive-TintedDark.png" width="150" alt="Dive icon, tinted"> | <img src="Icon/DiveTouch-Default.png" width="150" alt="Dive Touch icon"> |

Four directions were drawn and compared at sizes from 1024 down to 29 points:

![Four icon directions](Icon/Exploration.png)

- **Bowl and bead.** A form resting on a surface. It read as an upside-down person.
- **Plunge.** The path of a dive as one arc. Elegant when large, a stray hook when small.
- **Well.** Nested discs drifting toward the deep. Calm, but it could belong to any app.
- **Refraction.** The chosen one. It says "D", it says dive, it survives 29 points, and it can move.

Dive Touch passes a touch ring through the same waterline. It keeps a dark ground in both
appearances so the two apps are never confused in a list.

`tools/icon.sh` rebuilds everything: the Icon Composer documents, the flat 1024 point files, the
helper's PNGs, the Control Center symbol and the renders on this page. Change the proportions in
`DiveMark.swift`, never the output.

## Color

Black, white and one blue. The blue is always below the waterline or on something you can press.
Orange appears only when Dive needs a decision. Red appears only on Stop, on the sharing mark
and on failures. Everything adapts to light and dark, and neither is forced.

## States

| State | What the form does | What drives it |
| --- | --- | --- |
| Idle | The "D", drifting very slightly | Nothing |
| Connecting | The halves search for each other | Starting or pairing |
| Listening | Waves cross the waterline | Microphone level |
| Speaking | The submerged half sways | Level of the reply |
| Thinking | The depth separates into layers | A plan is being made |
| Acting | The layers step away one by one | Dive Touch is working |
| Confirming | The halves part, orange | A risky action is counting down |
| Interrupted | The halves close and hold still | You spoke over it |
| Disconnected | The "D", faded | The session ended as expected |
| Failed | The depth slips, red | Something went wrong |

Levels are measured. In Talk they come from the microphone meter, in Live from WebRTC's audio
statistics, read about eight times a second and only while Dive is in front. Nothing is invented
to look busy. The form stops drawing once a still state has settled, and Reduce Motion replaces
all movement with a cross-fade between still poses.

## Layout

The layout follows the space it is given and never asks which iPhone it is on.

- Narrow: form, words, one button. The column is centered on the display, even when the camera
  and status take one side.
- Wide and short: the form sits beside the words and the button.
- With the keyboard up on a short display, the form steps aside for the words.
- At accessibility text sizes, everything except the main button scrolls.

It has been designed and checked on iPhone Duo, folded and unfolded. Other iPhones use the
same rules but have not been reviewed yet.

| Folded | Unfolded |
| --- | --- |
| <img src="Screens/folded-light-live.png" width="230" alt="Folded, light"> | <img src="Screens/unfolded-light-live.png" width="470" alt="Unfolded, light"> |
| <img src="Screens/folded-dark-speaking.png" width="230" alt="Folded, dark"> | <img src="Screens/unfolded-dark-acting.png" width="470" alt="Unfolded, dark"> |
| <img src="Screens/folded-light-settings.png" width="230" alt="Settings, folded"> | <img src="Screens/unfolded-dark-snapshot.png" width="470" alt="Tap preview, unfolded"> |

Before and after:

![Before and after](Screens/before-after.png)

## Rules that must survive any redesign

- Every Live call asks first, says what is shared and what it costs, and can be cancelled.
- Nothing starts sharing by itself, from any entry point.
- What is being shared stays on screen for as long as it is, with Stop beside it.
- Allow phone actions starts on only when Dive Touch is paired, and says what it does.

## Looking at states

Debug builds can show any state without a microphone, a network or a helper:

```sh
xcrun simctl launch booted YOUR_PREFIX.stardive -DiveDemo speaking
```

The names are in [`App/Debug/DemoView.swift`](../../App/Debug/DemoView.swift). `moods` shows every
state at once, and `activity` with `-DiveDemoPhase acting` puts a sample on the Lock Screen.
