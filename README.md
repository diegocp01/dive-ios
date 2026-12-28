# Dive

Control your iPhone across apps by voice. Ask Dive about your screen or let it take action. Built for iOS 27 and later.

- **Live** streams your screen and microphone to GPT-Live 1.2. With **Allow phone actions** on, GPT-6.2 Sol Ultrafast can plan multi-step requests. The switch starts on when Dive Touch is paired. Dive asks before every call, and nothing is shared until you confirm.
- **Talk** is a voice and text fallback. After pairing Dive Touch, **Use Talk Instead** appears if OpenAI is off, no key is saved or Live encounters a streaming error. Talk uses on-device Apple Speech and local commands. With **Use OpenAI** on, GPT-6.1 Terra can interpret screenshots and plan actions.

**Dive Touch** carries out actions locally through XCTest in either mode. This independent developer build is based on [Stardive](https://github.com/DanielOu1208/stardive/tree/9b6167355567ea8e61b223c3ab4e98c788dea256) by Daniel Ou and includes a modified subset of [iCTRL](https://github.com/OpenMinis/iCTRL/tree/bd053710b614963fe9dfd50862b596ec791bc7f6) by OpenMinis. It is unaffiliated with Apple and OpenAI.

<img src="preview.png" alt="Dive on an unfolded iPhone Duo, ready to start Live" width="640">

| Ready | Speaking | Acting | Sharing question |
| --- | --- | --- | --- |
| <img src="Docs/Design/Screens/folded-light-live.png" alt="Folded, ready for Live" width="190"> | <img src="Docs/Design/Screens/folded-dark-speaking.png" alt="Folded, Dive speaking" width="190"> | <img src="Docs/Design/Screens/folded-light-acting.png" alt="Folded, Dive tapping" width="190"> | <img src="Docs/Design/Screens/folded-dark-consent.png" alt="Folded, the question before sharing" width="190"> |

The interface is documented in [Design](Docs/Design/README.md).

## Why two apps?

**Dive** listens, interprets your command and displays progress. **Dive Touch** performs gestures across apps through developer automation. Only open the helper when you intend to enable automation. It listens on the phone's loopback interface and requires a pairing approval. The Mac is used for development, installation and recovery.

## Build and install

Use a Mac with Xcode 27, [XcodeGen](https://github.com/yonaskolb/XcodeGen) 2.49.1 on PATH and a personal iPhone with iOS 27 or later, Developer Mode enabled and Xcode pairing complete. Open Xcode and add your Apple account. Use your own team and a unique reverse-domain prefix. The source retains Stardive project and scheme names.

```sh
cp Config/Local.xcconfig.example Config/Local.xcconfig
# Edit Config/Local.xcconfig before continuing.
tools/build-dive.sh
xcrun devicectl list devices
tools/install-dive.sh YOUR_IPHONE_UDID
```

Open Dive → Settings → OpenAI to save a dedicated API key in the phone Keychain. Alternatively, set OPENAI_API_KEY in a private, gitignored .env.local file and run `tools/install-dive.sh YOUR_IPHONE_UDID .env.local --key-only` after opening Dive. This restarts the app and verifies the first key import. It never overwrites an existing key. Enable Use OpenAI separately. **Test Connection** checks GPT-Live 1.2 model access. It does not start a call or check Sol or Terra. Personal team builds can require re-signing after seven days. If you see a signing error, check your profiles and app limits before making changes.

## First use

1. Open **Dive** and tap **Set Up Live** to save a key and enable **Use OpenAI**. Enable Live Activities. You can use Live read-only without pairing a helper.
2. For phone actions, open **Dive Touch**, allow notifications and approve iOS automation. The **Automation Running** banner belongs to this helper. Return to Dive, tap the Dive Touch button at the top left, then **Connect**. Hold the authorization notification and choose **Allow** for Dive. Decline unexpected requests.
3. Hide private notifications. Tap **Start Live**, leave **Allow phone actions** on or turn it off to only ask questions, then approve microphone and full-display sharing. Stay present and keep the phone unlocked. With actions on, try “Open Clock, switch to Stopwatch, then go to Timers.”
4. Say **“Thank you, goodbye”** to end Live and shut down paired Dive Touch. “Thank you” alone keeps the call open. To leave the helper running, say or tap **Stop Live**. You can also tap the Dive Touch button and choose **End Automation**. Reopen Dive Touch to use it again. A phone restart may require relaunch from the Mac.

In Control Center, add **Start Dive** and **Stop Dive**. Start opens setup or the Live consent screen, just like the Shortcuts action. Stop ends the session and leaves the helper ready.

## Talk fallback

If Live is unavailable, pair Dive Touch and tap **Use Talk Instead**. Grant microphone and speech recognition access for on-device US English recognition. Try “Open Calculator”, pause for it to open, then “Tap seven”. You can also type a request while Talk is running. Say “Stop listening” or tap **Stop Listening** to finish. Talk never starts automatically.

- **Gestures.** Try “Press and hold Weather,” “Double tap the picture,” “Scroll down a little,” “Go back” or “Show the app switcher.” With OpenAI you can also describe a drag or specify a scroll distance such as 20 percent. Local mode understands exact labels, small scrolls, back and the switcher. Back uses a left-edge swipe and depends on app support. The switcher gesture assumes a Home indicator.
- **Visual checks.** Dive compares reduced grayscale images and visible controls after action batches in OpenAI mode. It rechecks new gestures before sending them. An unchanged screen can stop an immediate repeat. Animation can cause false changes, and tiny details can be missed.
- **Follow-ups.** With OpenAI enabled, ask a question, wait for the result, then say “Now use that one.” Remember follow-ups defaults on and includes up to four completed exchanges, capped at 240 characters per side. Turn it off in Settings, say “Clear session memory,” choose Clear Session Memory in the ⋯ menu or end the session. Earlier requests already sent to OpenAI cannot be recalled.
- **Speak replies.** Enable this in Settings to hear short answers using the iPhone voice. Nearby people may hear them. Speech recognition pauses during playback. Use Skip Reply in Dive or Stop in the Live Activity or Control Center.

## Live screen and voice (experimental)

With Use OpenAI enabled, tap **Start Live** to share your entire display and microphone with GPT-Live 1.2. Hide notifications first. The call replies aloud and ends after ten minutes. **Allow phone actions** starts on when Dive Touch is paired and lets GPT-6.2 Sol Ultrafast plan multi-step requests. Turn it off for a call to only ask questions. Without the helper it stays off. Action planning incurs separate API charges. Use **Stop Live** before opening anything private.

See [Live setup, costs and device checks](Docs/LiveStreaming.md). This mode needs a physical iPhone. The first build downloads the pinned WebRTC framework through Swift Package Manager.

Live can also ask Sol to identify an icon-only button by its appearance across apps. This needs a native control and a matching image. Update **both Dive and Dive Touch** for this feature. See [how icon selection works](Docs/LiveStreaming.md#icon-only-controls).

## Watching and steering

Speak in Live or use voice and text in the Talk fallback. In Talk you can interrupt a task with “Stop” or give a correction as it works. Try “Open Clock and switch to Timers” or “Type spring gardens in the search field and leave it there.” Check the result before continuing.

On iPhones with a Dynamic Island, a blue dot shows the last target on a small phone outline when iOS displays the Live Activity. Reopen Dive for a marked snapshot of the target or tap sequence. The app keeps the most recent preview in memory for up to 20 seconds for taps or 45 seconds for guidance. Dismiss it with × or stop listening. The preview shows the screen at decision time. There is no floating cursor over other apps.

In Talk with OpenAI enabled, Dive sends the current task, prior steps, screenshot and numbered controls to GPT-6.1 Terra. It begins planning on partial speech, streams actions, then asks the model to check a fresh screen after a batch. Screens and model responses can be stale or mistaken. The local mode has a small set of basic commands. This independent implementation was inspired by [OpenAI Skydive](https://openai.com/index/meet-skydive/). Talk uses snapshots and on-device transcription. Live uses continuous screen and microphone sharing.

**Privacy.** In Talk, Apple Speech transcribes on device. The cloud switch defaults off. When enabled, billable requests may send partial words, transcripts, recent actions, visible controls and screenshots including notifications directly to OpenAI. Terra and Sol requests use store=false. Live shares continuous audio and video for the duration of your call. No OpenRouter or ChatGPT session is needed. App lookup may use Apple's store if the local catalog lacks a match. Avoid sensitive screens. The app asks you to complete recognized risky actions yourself. Labels and model output can be wrong. A misdirected gesture or an unrecognized destructive action remains possible.

## Why Stardive?

We wanted the iPhone to control its own apps, work with personal-team signing and keep the VPN slot free. Here is what we found when choosing a base.

| Project | What mattered for Dive |
| --- | --- |
| [Stardive](https://github.com/DanielOu1208/stardive/tree/9b6167355567ea8e61b223c3ab4e98c788dea256) | Its XCTest helper ran on the phone with a seven-day signing profile and no VPN. Dive uses this approach with local commands and optional direct OpenAI access. |
| [Mobile Dive](https://github.com/PallavAg/mobile-dive) | The ChatGPT integration used a Network Extension and required a Rust build. |
| [Skydive iOS](https://github.com/JuanQuenga/skydive-ios) | Its WebRTC approach used a Network Extension that could displace an existing VPN. |
| [Pocketdive](https://github.com/Samraaj/Pocketdive) | The phone controls a Mac. |
| [a13n Go](https://github.com/saurlax/a13n-go) | The project targets Android. |

## What happens if the screen changes?

For a batch of taps, [the client](Core/RunnerClient/Sources/RunnerClient/RunnerClient+PhoneControl.swift) sends the width and height of the screen it observed. [Dive Touch](vendor/iCTRL/iCTRLUITests/ActionHandler.swift) checks those dimensions before starting the batch and rejects a mismatch. The check cannot catch a layout change that keeps the same dimensions. Keep the phone in the same position until the gesture finishes. Folding between taps remains untested.

## Scope and verification

In the initial build on iPhone Duo with iOS 27.4 we verified signing, on-device pairing, a successful OpenAI connection, opening Calculator and pressing 7 by voice with OpenAI enabled, and returning Home. Talk uses Terra for visual planning. Live tests on the unfolded phone have verified app switching, display readback, named key taps and clearing Calculator. See [Live checks](Docs/LiveStreaming.md) for the current limits. The app targets iPhones running iOS 27 and later. Only iPhone Duo has been tested on hardware. Other layouts and folding mid-gesture remain experimental. The helper uses developer services and private interfaces that may change with iOS. This is a personal development project, not an App Store distribution.

Run `tools/check-dive.sh` for offline Swift package tests and the Stardive scheme on an iPhone simulator for app tests. The opt-in Dive OpenAI test uses bundled sample images and incurs API costs. Never check credentials or signing files into source control.

## Credits and changes

* [Stardive by Daniel Ou](https://github.com/DanielOu1208/stardive) provided the Swift app, speech pipeline, agent loop, Live Activity, action protocol and tests. The original project includes contributions to iCTRL.
* [OpenMinis iCTRL](https://github.com/OpenMinis/iCTRL) provided the touch runner. Dive adapts [iCTRL’s iPhone Duo display and touch changes](https://github.com/OpenMinis/iCTRL/commit/3776b77c00c2783832084baf6e3a8eff9f311817) for full-screen apps. Dive retains the runner source and icons needed for this build. See [vendoring notes](vendor/VENDORED.md) and [third-party notices](vendor/iCTRL/NOTICE.md).
* Dive adds direct OpenAI access, local command matching, a new interface, a Keychain handoff, manual completion for detected sensitive actions, loopback-only control and screen-size guards for folding.
* [PallavAg and the Mobile Dive contributors](https://github.com/PallavAg/mobile-dive/tree/24a3bb13ecf214778430eee8c4b5f447b47b5d44) inspired this update. We studied their [local command handling and gestures](https://github.com/PallavAg/mobile-dive/blob/24a3bb13ecf214778430eee8c4b5f447b47b5d44/iOS/App/PhoneMove.swift), [screen comparisons](https://github.com/PallavAg/mobile-dive/blob/24a3bb13ecf214778430eee8c4b5f447b47b5d44/iOS/App/ScreenPatch.swift), [call context](https://github.com/PallavAg/mobile-dive/blob/24a3bb13ecf214778430eee8c4b5f447b47b5d44/iOS/App/CallMemory.swift), [spoken replies](https://github.com/PallavAg/mobile-dive/blob/24a3bb13ecf214778430eee8c4b5f447b47b5d44/iOS/App/SpokenReply.swift) and [Control Center workflow](https://github.com/PallavAg/mobile-dive/blob/24a3bb13ecf214778430eee8c4b5f447b47b5d44/Docs/ControlCenter.md). Dive implements these ideas independently in Swift using its existing helper. Mobile Dive is [Apache-2.0](https://github.com/PallavAg/mobile-dive/blob/24a3bb13ecf214778430eee8c4b5f447b47b5d44/LICENSE).
* [WebRTC](https://webrtc.org/) and [stasel/WebRTC](https://github.com/stasel/WebRTC/tree/159.0.0) provide native audio, video and data transport. Their [notices](App/Acknowledgements) are bundled with Dive. The Live capture flow also draws on the [Mobile Dive screen picker design](https://github.com/PallavAg/mobile-dive/blob/24a3bb13ecf214778430eee8c4b5f447b47b5d44/iOS/App/Capture.swift).
* [Skydive iOS](https://github.com/JuanQuenga/skydive-ios), [Pocketdive](https://github.com/Samraaj/Pocketdive) and [a13n Go](https://github.com/saurlax/a13n-go) were reviewed for comparison. No code from those three repositories was incorporated.

Distributed under [Apache 2.0](LICENSE). See [NOTICE](NOTICE) and [iCTRL's license](vendor/iCTRL/LICENSE).
