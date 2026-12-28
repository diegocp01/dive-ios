import ActivityKit
import AVFoundation
import Speech
import SwiftUI

/// Text pages share one reading layout.
private struct InformationPage<Content: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder let content: Content
    var body: some View {
        Form { content }.navigationTitle(title).navigationBarTitleDisplayMode(.inline)
    }
}

struct LiveInformation: View {
    var body: some View {
        InformationPage(title: "Live") {
            Section {
                Explanation(symbol: "rectangle.inset.filled.and.person.filled", title: "Continuous sharing",
                            text: "OpenAI receives live video of your display and your microphone. Dive asks before every call.")
                Explanation(symbol: "hand.tap", title: "Actions are optional",
                            text: "They start on when Dive Touch is paired. Turn them off before a call to only ask questions.")
                Explanation(symbol: "hand.wave", title: "Say goodbye",
                            text: "“Thank you, goodbye” ends Live and stops paired Dive Touch. “Thank you” keeps the call open. Say “Stop Live” to leave the helper running.")
                Explanation(symbol: "timer", title: "Ten minutes per call", text: "Live then ends and stops sharing. It never starts on its own.")
            }
            Section {
                LabeledContent("Active minute", value: "About $0.07")
                LabeledContent("Actions", value: "Billed separately")
            } header: { Text("Cost") } footer: { Text("Charged by OpenAI to your key. Check current rates and set a project limit.") }
        }
    }
}

struct ControlCenterInformation: View {
    var body: some View {
        InformationPage(title: "Control Center") {
            Section {
                Explanation(symbol: "plus.circle", title: "Add the controls", text: "In Control Center choose Add a Control, then add Start Dive and Stop Dive.")
                Explanation(symbol: "play.circle", title: "Start Dive", text: "Opens Dive at the sharing question, or at setup. It never starts sharing by itself.")
                Explanation(symbol: "stop.circle", title: "Stop Dive", text: "Ends the session from any app and leaves Dive Touch running.")
            } footer: {
                Text("“Start Dive” also works from Shortcuts, Siri and the Action button.")
            }
        }
    }
}

struct PrivacySettings: View {
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scene
    @State private var microphone = AVAudioApplication.shared.recordPermission
    @State private var speech = SFSpeechRecognizer.authorizationStatus()
    @State private var activities = ActivityAuthorizationInfo().areActivitiesEnabled

    var body: some View {
        InformationPage(title: "Privacy & Permissions") {
            Section {
                LabeledContent("Microphone", value: microphone == .granted ? "Allowed" : microphone == .denied ? "Off" : "Not Asked Yet")
                LabeledContent("Speech Recognition", value: speech == .authorized ? "Allowed" : speech == .notDetermined ? "Not Asked Yet" : "Off")
                LabeledContent("Live Activities", value: activities ? "Allowed" : "Off")
                Button("Open iPhone Settings") { if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) } }
            } header: { Text("Permissions") } footer: {
                Text("Dive uses Live Activities so you can always see that it is running and stop it from other apps.")
            }
            Section("What leaves this iPhone") {
                Explanation(symbol: "iphone", title: "Talk without OpenAI", text: "Nothing. Apple Speech recognizes US English on this iPhone.")
                Explanation(symbol: "text.bubble", title: "Talk with OpenAI", text: "Your transcript, screenshots, visible controls and recent steps.")
                Explanation(symbol: "rectangle.inset.filled.and.person.filled", title: "Live", text: "Continuous screen video and microphone audio until you stop.")
            }
            Section("Stay in control") {
                Explanation(symbol: "eye", title: "Stay present", text: "Keep the iPhone unlocked and check each action, especially after folding. Labels and answers can be wrong.")
                Explanation(symbol: "lock", title: "Stop before private screens", text: "Dive asks you to finish sensitive steps it recognizes yourself. It may not recognize them all.")
                Explanation(symbol: "timer", title: "Quiet sessions end", text: "Talk stops after three minutes without a command.")
            }
        }
        .onChange(of: scene) { _, scene in
            guard scene == .active else { return }
            microphone = AVAudioApplication.shared.recordPermission
            speech = SFSpeechRecognizer.authorizationStatus()
            activities = ActivityAuthorizationInfo().areActivitiesEnabled
        }
    }
}

struct AdvancedSettings: View {
    @EnvironmentObject private var session: SessionController

    var body: some View {
        InformationPage(title: "Advanced") {
            Section {
                if !session.liveOutcome.isEmpty { Text(session.liveOutcome) }
                Text(session.liveTiming.isEmpty ? "No action time available" : session.liveTiming).monospacedDigit()
                    .foregroundStyle(session.liveTiming.isEmpty ? .secondary : .primary)
            } header: { Text("Live response") } footer: {
                Text("Time from the last words Dive received to the first action it sent, for the most recent request.")
            }
            Section("Dive Touch") {
                LabeledContent("Reported display", value: session.touchScreen.isEmpty ? "Not Checked" : session.touchScreen)
                NavigationLink("Recent Taps") { RecentTapsView() }
            }
            Section("Models") {
                LabeledContent("Live", value: "GPT-Live 1.2")
                LabeledContent("Live actions", value: "GPT-6.2 Sol Ultrafast")
                LabeledContent("Talk fallback", value: session.online ? "GPT-6.1 Terra" : "On This iPhone")
                LabeledContent("Speech in Talk", value: "Apple Speech")
            }
        }
    }
}

struct AboutView: View {
    private var version: String {
        let info = Bundle.main.infoDictionary
        return "\(info?["CFBundleShortVersionString"] as? String ?? "") (\(info?["CFBundleVersion"] as? String ?? ""))"
    }

    var body: some View {
        Form {
            Section {
                VStack(spacing: Space.m) {
                    DiveFormStill(mood: .idle).frame(height: 72)
                    Text("Dive").font(.title2.bold())
                    Text("Version \(version)").font(.subheadline).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity).padding(.vertical, Space.l)
                .accessibilityElement(children: .combine)
            }
            .listRowBackground(Color.clear)
            Section {
                Link("Stardive by Daniel Ou", destination: URL(string: "https://github.com/DanielOu1208/stardive")!)
                Link("iCTRL by OpenMinis", destination: URL(string: "https://github.com/OpenMinis/iCTRL")!)
                Link("Mobile Dive by PallavAg", destination: URL(string: "https://github.com/PallavAg/mobile-dive")!)
            } header: { Text("Acknowledgements") } footer: {
                Text("Dive is built from Stardive and iCTRL. Mobile Dive informed its interaction design.")
            }
            Section("Licenses") {
                NavigationLink("WebRTC") { LicenseView(title: "WebRTC", file: "WebRTC") }
                NavigationLink("WebRTC for Apple platforms") { LicenseView(title: "stasel/WebRTC", file: "WebRTCPackage") }
            }
            Section {} footer: { Text("Dive is an independent project, not affiliated with Apple or OpenAI.") }
        }
        .navigationTitle("About").navigationBarTitleDisplayMode(.inline)
    }
}

private struct LicenseView: View {
    let title: String, file: String
    private var text: String {
        Bundle.main.url(forResource: file, withExtension: "txt").flatMap { try? String(contentsOf: $0, encoding: .utf8) }
            ?? "The license text is in App/Acknowledgements in the source."
    }
    var body: some View {
        ScrollView {
            Text(text).font(.footnote).textSelection(.enabled)
                .frame(maxWidth: Space.reading, alignment: .leading).padding(Space.xl).frame(maxWidth: .infinity)
        }
        .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
    }
}
