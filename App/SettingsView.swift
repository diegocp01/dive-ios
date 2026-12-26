// Modified for Dive from Stardive. See NOTICE.
import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var session: SessionController

    var body: some View {
        NavigationStack {
            Form {
                Section("Reasoning") {
                    ProviderRow(provider: .openAI)
                    Toggle("Use OpenAI", isOn: $session.useCloud)
                        .disabled(!session.hasKey)
                    Text("Live uses GPT-Live 1.2 for screen and voice, with GPT-6.2 Sol Ultrafast for optional actions. OpenAI receives shared screens and speech. Notifications may be visible. API charges apply.").font(.footnote).foregroundStyle(.secondary)
                }
                Section("Talk fallback") {
                    Text("If Live is unavailable, choose Talk for on-device commands. With Use OpenAI on, Talk sends transcripts and screenshots to GPT-6.1 Terra.").font(.footnote)
                    Toggle("Remember follow-ups", isOn: $session.memoryEnabled)
                        .disabled(!session.online)
                    Text("With OpenAI, include the last four completed exchanges during this session. Say “Clear session memory” to forget them.").font(.footnote)
                    Toggle("Speak replies", isOn: $session.speakReplies)
                    Text("Answers play aloud. Recognition pauses while Dive speaks. Use Stop in the Live Activity or Control Center to interrupt.").font(.footnote)
                }
                Section("Phone control") {
                    Text("In Control Center, add Start Dive and Stop Dive. Set up microphone access and Live Activities here first. The controls leave Dive Touch running.")
                    Text("Open Dive Touch first. The Automation Running banner means the touch helper is active. Stop listening ends voice input. End Automation also shuts down the helper.")
                    Text("Talk uses on-device US English recognition. Keep it unlocked. Stop before passwords or private screens. Listening ends after three quiet minutes. Check each action, especially after folding.")
                    Text("Live asks before streaming your screen and microphone to OpenAI. It replies aloud and ends after ten minutes. Start Dive opens Live setup or consent.")
                    NavigationLink("Recent taps") { RecentTapsView() }
                }
                Section {
                    Text("Built from Stardive and iCTRL. Independent of Apple and OpenAI.")
                    Link("Mobile Dive · interaction design reference", destination: URL(string: "https://github.com/PallavAg/mobile-dive")!)
                    Link("Stardive source", destination: URL(string: "https://github.com/DanielOu1208/stardive")!)
                }
            }
            .navigationTitle("Settings")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", systemImage: "checkmark") { dismiss() }
                        .accessibilityIdentifier("settings-done")
                }
            }
        }
    }
}

private struct RecentTapsView: View {
    @EnvironmentObject private var session: SessionController
    @State private var taps: [String] = []

    var body: some View {
        List {
            if taps.isEmpty {
                Text("No recent taps").foregroundStyle(.secondary)
            } else {
                Section {
                    ForEach(taps.indices, id: \.self) { index in
                        Text(taps[index]).monospacedDigit()
                    }
                } footer: {
                    Text("Newest first. Each attempted tap shows the target, screen coordinates and age of the screen used to choose it. Up to 20 entries stay in memory until the app quits.")
                }
                Button("Clear tap history", role: .destructive) {
                    session.clearTaps()
                    taps = []
                }
            }
        }
        .navigationTitle("Recent taps")
        .onAppear { taps = session.recentTaps }
    }
}

private struct ProviderRow: View {
    let provider: KeyProvider
    @State private var saved = false

    var body: some View {
        NavigationLink {
            KeyEditor(provider: provider, saved: $saved)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "key.fill")
                    .font(.body.weight(.medium))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(Color.indigo, in: .rect(cornerRadius: 9))
                VStack(alignment: .leading, spacing: 3) {
                    Text(provider.rawValue)
                    Text("Optional screen reasoning")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if saved {
                    Label("Saved", systemImage: "checkmark.circle.fill")
                        .font(.subheadline)
                        .foregroundStyle(.green)
                } else {
                    Text("Add").foregroundStyle(.tint)
                }
            }
            .padding(.vertical, 5)
        }
        .accessibilityIdentifier("provider-\(provider.account.rawValue)")
        .onAppear { saved = SecretStore.get(provider.account) != nil }
    }
}

private struct KeyEditor: View {
    let provider: KeyProvider
    @Binding var saved: Bool
    @EnvironmentObject private var session: SessionController
    @State private var draft = ""
    @State private var replacing = false
    @State private var confirmingRemoval = false
    @State private var testing = false
    @State private var result: KeyProvider.Check?
    @State private var storageError: String?

    private var editing: Bool { !saved || replacing }
    private var input: String? { KeyProvider.cleaned(draft) }

    var body: some View {
        Form {
            Section {
                if editing {
                    HStack {
                        Image(systemName: "key.fill").foregroundStyle(.secondary)
                        SecureField(replacing ? "New API key" : "Paste API key", text: $draft)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .privacySensitive()
                            .accessibilityIdentifier("key-input")
                            .onChange(of: draft) { resetFeedback() }
                    }
                    if !draft.isEmpty && input == nil {
                        Text("Enter a single key without spaces.").foregroundStyle(.red)
                    }
                    Button(replacing ? "Save Replacement" : "Save Key", action: save)
                        .disabled(input == nil || result == .rejected)
                        .accessibilityIdentifier("save-key")
                    if replacing {
                        Button("Cancel Replacement", role: .cancel) { finishEditing() }
                    }
                } else {
                    Label("Saved in Keychain", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    Button("Replace Key") {
                        resetFeedback()
                        replacing = true
                    }
                }
            } header: {
                Text("API Key")
            } footer: {
                if replacing {
                    Text("The saved key stays in use until you save its replacement.")
                } else {
                    Text("Your API key stays in this iPhone’s Keychain. Enable Use OpenAI to allow screen sharing.")
                }
            }

            Section {
                Button {
                    resetFeedback()
                    testing = true
                } label: {
                    HStack {
                        Label("Test Connection", systemImage: "network")
                        Spacer()
                        if testing { ProgressView() }
                    }
                }
                .disabled(editing && input == nil)
                .accessibilityIdentifier("test-key")
                if let result {
                    Label(result.message, systemImage: result == .accepted ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(result == .accepted ? Color.green : Color.orange)
                        .font(.subheadline)
                }
            } footer: {
                Text("Checks GPT-Live 1.2 model access without sending audio or screenshots. Streaming and action planning are tested only when used.")
            }

            Section {
                Link(destination: provider.dashboard) {
                    Label("Get API key from \(provider.rawValue)", systemImage: "arrow.up.right.square")
                }
                if !editing {
                    Button("Remove Key", role: .destructive) { confirmingRemoval = true }
                        .accessibilityIdentifier("remove-key")
                }
            }
        }
        .disabled(testing)
        .navigationTitle(provider.rawValue)
        .task(id: testing) {
            guard testing else { return }
            guard let key = editing ? input : SecretStore.get(provider.account) else {
                storageError = "Couldn’t read the key. Reopen Settings and try again."
                testing = false
                return
            }
            let check = await provider.check(key: key)
            guard !Task.isCancelled else { return }
            result = check
            testing = false
        }
        .alert("Remove \(provider.rawValue) key?", isPresented: $confirmingRemoval) {
            Button("Remove", role: .destructive) {
                guard session.canConfigure else { return }
                guard SecretStore.remove(provider.account) else {
                    storageError = "Couldn’t remove the key. Try again."
                    return
                }
                saved = false
                finishEditing()
                session.settingsDidChange()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This deletes the key from this iPhone. It won’t revoke it at \(provider.rawValue).")
        }
        .alert("Keychain", isPresented: Binding(get: { storageError != nil }, set: { if !$0 { storageError = nil } })) {
            Button("OK") {}
        } message: {
            Text(storageError ?? "")
        }
    }

    private func save() {
        guard session.canConfigure, let input else { return }
        guard SecretStore.set(input, for: provider.account) else {
            storageError = "Couldn’t save the key. Try again."
            return
        }
        saved = true
        finishEditing()
        session.settingsDidChange()
    }

    private func finishEditing() {
        draft = ""
        replacing = false
        resetFeedback()
    }

    private func resetFeedback() {
        result = nil
        storageError = nil
    }
}
