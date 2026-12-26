# Live screen and voice

Live is an experimental, opt-in iPhone mode inspired by [Skydive](https://openai.com/index/meet-skydive/). Talk remains available for short commands and on-device speech recognition. Live requires an iOS 27 device with full-display sharing, microphone permission, Live Activities, a network connection and a personal project key with GPT-Live access. The existing Test Connection button checks Terra separately.

## Try it safely

1. Enable **Use OpenAI** in Dive. Hide notifications, use headphones and open a non-sensitive test screen. Avoid passwords, private messages and payments.
2. Tap **Start Live**. Leave **Allow phone actions** off. Confirm screen and microphone sharing and choose the entire display in the iOS picker. Keep Dive in front until it says Live. System audio capture is off. Your microphone can still pick up nearby voices.
3. Switch to Calculator by hand. Ask “What number do you see?” Change the number manually and ask again. Ask Dive to press a number and confirm the display stays unchanged in read-only mode.
4. Tap **Stop Live** or use the Live Activity or Control Center stop control. Check that screen and microphone indicators disappear. “Stop listening” also ends Live when recognized. Use the physical controls if the voice connection stalls.
5. To try actions, pair Dive Touch first, start a new Live call and explicitly enable **Allow phone actions**. Try “Open Calculator.” Wait for it to open, then say “Press five.” Check that one digit appears. Speak a complete request each time. Start a second command while an action is in progress and verify the first one stops. A gesture already dispatched can finish. End Automation is separate and shuts down Dive Touch.

## What leaves the phone

- **Live** sends screen video and microphone audio directly to OpenAI. The assistant speaks through the WebRTC audio track. The call has its own conversational context regardless of Talk settings. End the call before opening anything private. Dive writes no media recording. This does not guarantee deletion by the provider.
- **Actions** additionally send command text, screenshots, visible controls and step history to Terra when the loop uses it. A successful result or interruption is reported back to Live. Dive Touch stays local. Live can mishear people or other audio and the action model can misidentify a control. Detected sensitive steps require manual completion. Stay present.
- **Billing** starts when a session is created. At [OpenAI’s example rates](https://developers.openai.com/api/docs/guides/voice-latency-cost#estimate-conversation-costs), ten active minutes with video cost roughly $0.70 plus separate Terra usage. The ten-minute timer limits one call, not project spending. Check current rates and set project limits.
- This is a personal build. Dive uses your own Keychain key to POST the offer to api.openai.com over HTTPS, refusing redirects. Never ship a shared key in the app. A distributed service should use server-side credentials and enforce per-user limits.

## Implementation

[LiveScreen](../App/LiveScreen.swift) presents [Apple's picker](https://developer.apple.com/documentation/screencapturekit), requires a display filter and waits for a frame before connecting. The app declares both screen-capture and audio background modes for [cross-app sharing on iOS](https://developer.apple.com/documentation/screencapturekit/capturing-screen-content-on-ios). It keeps the newest pixel buffer, targets a 1280-pixel long edge when dimensions are known, and feeds WebRTC about six times per second at most. A still display refreshes roughly once a second. During an app switch, a blank or suspended frame clears the old surface and blocks new gestures. The stream has up to three seconds to deliver a fresh frame of the same size. An explicit stop or capture error ends the call. Mobile Dive's [capture design](https://github.com/PallavAg/mobile-dive/blob/24a3bb13ecf214778430eee8c4b5f447b47b5d44/iOS/App/Capture.swift) informed this implementation.

[LivePeer](../App/LivePeer.swift) negotiates Opus, send-only H.264 and an ordered oai-events channel together using the [Live WebRTC API](https://developers.openai.com/api/docs/guides/voice-webrtc). It enables media after session.started. WebRTC owns the microphone. Apple Speech and the local reply synthesizer stay idle. No camera, VPN, proxy or separate server is required.

[LiveCall](../App/LiveCall.swift) pairs a [client delegation](https://developers.openai.com/api/docs/guides/live-delegation) with recent microphone transcript fragments. A delegation contains no command text. [LiveTurns](../App/LiveProtocol.swift) waits briefly for trailing words and rejects stale, repeated or unpaired requests. This is a timing heuristic, not speaker authentication. A single launch request can use a unique exact name from the helper’s installed apps or local launch history. Dive checks foreground identity after launching. For a literal request to press one visible key or button, [LiveControlModel](../App/LiveControlModel.swift) can select a unique match locally. AgentLoop still applies its safety checks. Dive Touch looks up the exact control again and asks XCTest to tap it once. This path works when the screenshot and control list disagree about the dimensions of an unfolded display. Install both apps together. An older helper cannot perform this action and Dive will not retry it using coordinates.

Other requests use Terra with one spoken instruction and fresh observations through Dive Touch. An action count means the helper acknowledged those actions. Check the actual outcome. It checks lock state, cancels on new speech and rechecks screen targets before gestures. Live's video is separate from Terra's screenshots.

Stopping revokes action access, cancels tasks, stops capture and audio, sends session.close when possible and closes the peer without reconnecting. The call also ends on capture failure, observed frame resize, protected data loss, system audio deactivation, connection failure or stalled video output. A silent static screen and a stalled capture source can look alike. Keep the display in one orientation and stop before folding.

## Verification

The simulator suite tests a muted native offer, signaling format, turn matching, frame replacement, resize, revocation and stale screens. It runs without an API key. The simulator SDK lacks ScreenCaptureKit and Live reports that sharing is unavailable there. A separate developer probe reached session.started and verified increasing outbound video bytes with generated frames and microphone input disabled.

On an iPhone we verified the sharing picker, spoken replies, a successful lock check and opening an app by voice. An isolated offline action test on the unfolded display entered a single digit using the named control path. Further device checks include cross-app capture, speaker echo, interruption during an action, screen lock, loss of network, folding and repeated start/stop. Check for a fresh consent screen on every call. No latency or battery comparison with Skydive has been established.
