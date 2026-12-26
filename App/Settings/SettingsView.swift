// Modified for Dive from Stardive. See NOTICE.
import SwiftUI

/// The first level holds what people change. Explanations and technical detail are one level down.
struct SettingsView: View {
    enum Page: Hashable { case openAI, live, connection, privacy, controls, advanced, about }

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var session: SessionController
    @State private var path: [Page]

    init(start: Page? = nil) { _path = State(initialValue: start.map { [$0] } ?? []) }

    var body: some View {
        NavigationStack(path: $path) {
            Form {
                Section {
                    row("OpenAI", "key", .openAI, value: !session.hasKey ? "Add Key" : session.useCloud ? "On" : "Off")
                        .accessibilityIdentifier("provider-\(KeyProvider.openAI.account.rawValue)")
                    row("Dive Touch", "hand.tap", .connection, value: session.paired ? "Paired" : "Not Connected")
                }
                Section {
                    Toggle(isOn: $session.speakReplies) { label("Speak Replies", "speaker.wave.2") }
                    Toggle(isOn: $session.memoryEnabled) { label("Remember Follow-Ups", "arrow.turn.down.right") }
                        .disabled(!session.online)
                } header: {
                    Text("Talk Fallback")
                } footer: {
                    Text("Talk is offered when Live is unavailable. Listening pauses while Dive speaks. With OpenAI on, Dive can use your last four exchanges until the session ends.")
                }
                Section {
                    row("Live", "rectangle.inset.filled.and.person.filled", .live)
                    row("Control Center", "switch.2", .controls)
                    row("Privacy & Permissions", "hand.raised", .privacy)
                }
                Section {
                    row("Advanced", "wrench.adjustable", .advanced)
                    row("About", "info.circle", .about)
                }
            }
            .navigationTitle("Settings")
            .navigationDestination(for: Page.self) { page in
                Group {
                    switch page {
                    case .openAI: OpenAISettings()
                    case .live: LiveInformation()
                    case .connection: ConnectionView()
                    case .privacy: PrivacySettings()
                    case .controls: ControlCenterInformation()
                    case .advanced: AdvancedSettings()
                    case .about: AboutView()
                    }
                }
                .toolbar { done }
            }
            .toolbar { done }
        }
        .tint(DivePalette.accent)
    }

    private var done: some ToolbarContent {
        ToolbarItem(placement: .confirmationAction) {
            Button("Done", systemImage: "checkmark") { dismiss() }.accessibilityIdentifier("settings-done")
        }
    }

    private func label(_ title: LocalizedStringKey, _ symbol: String) -> some View {
        Label { Text(title) } icon: { Image(systemName: symbol).foregroundStyle(DivePalette.ink) }
    }

    private func row(_ title: LocalizedStringKey, _ symbol: String, _ page: Page, value: LocalizedStringKey? = nil) -> some View {
        NavigationLink(value: page) {
            if let value { LabeledContent { Text(value) } label: { label(title, symbol) } } else { label(title, symbol) }
        }
    }
}
