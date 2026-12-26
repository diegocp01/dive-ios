import SwiftUI

/// Asked before every Live call. Phone actions start on when Dive Touch is paired, and can be
/// turned off for the call. Nothing is shared until the button is pressed.
struct LiveConsent: View {
    let paired: Bool
    let choose: (Bool?) -> Void
    @State private var actions: Bool
    @Environment(\.dynamicTypeSize) private var type

    init(paired: Bool, choose: @escaping (Bool?) -> Void) {
        self.paired = paired
        self.choose = choose
        _actions = State(initialValue: Self.allowsActionsByDefault(paired: paired))
    }

    /// Without the helper there is nothing to carry an action out.
    static func allowsActionsByDefault(paired: Bool) -> Bool { paired }

    var body: some View {
        NavigationStack {
            ScrollViewReader { scroll in ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    Text("Share your screen and microphone?").font(.title2.bold())
                        .accessibilityAddTraits(.isHeader)
                    VStack(spacing: Space.l) {
                        Explanation(symbol: "rectangle.inset.filled.and.person.filled", title: "OpenAI sees and hears",
                                    text: "Live video of your entire display and your microphone, even in other apps. Hide notifications and stop before private screens.")
                        Explanation(symbol: "speaker.wave.2", title: "Dive talks back",
                                    text: "GPT-Live 1.2 replies aloud and remembers this call. Use headphones.")
                        Explanation(symbol: "stop.circle", title: "You can stop at any time",
                                    text: "Use Stop in Dive, the Live Activity or Control Center, or end screen sharing.")
                    }
                    Divider()
                    VStack(alignment: .leading, spacing: Space.s) {
                        Toggle("Allow phone actions", isOn: $actions).font(.headline).disabled(!paired)
                            .tint(DivePalette.accent).accessibilityIdentifier("allow-actions")
                        Text(detail).font(.subheadline).foregroundStyle(.secondary)
                            .contentTransition(.opacity)
                    }
                    .padding(.bottom, Space.l)
                    .id("actions")
                    // Very large type needs the whole sheet, so the button follows the explanations.
                    if type.isAccessibilitySize { decision }
                }
                .padding(.horizontal, Space.xl)
                .frame(maxWidth: Space.reading)
                .frame(maxWidth: .infinity)
                .animation(.diveQuick, value: actions)
            }
            .scrollBounceBehavior(.basedOnSize)
            // Turning actions on explains more, so make sure all of it can be read.
            .onChange(of: actions) { withAnimation(.diveQuick) { scroll.scrollTo("actions", anchor: .bottom) } } }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if !type.isAccessibilitySize { decision.padding(.horizontal, Space.xl).padding(.vertical, Space.m) }
            }
            .background(DivePalette.paper)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") { choose(nil) }.tint(DivePalette.ink)
                }
            }
        }
        .presentationDragIndicator(.hidden)
    }

    private var decision: some View {
        VStack(spacing: Space.m) {
            PrimaryButton(title: "Share Screen and Microphone") { choose(actions) }
                .accessibilityIdentifier("share-live")
            Text("About $0.07 per active minute, plus separate Sol Ultrafast charges for actions. Ends after 10 minutes.")
                .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: Space.controls)
        .frame(maxWidth: .infinity)
        .background(DivePalette.paper)
    }

    private var detail: LocalizedStringKey {
        if actions {
            return "Dive Touch can tap, swipe and type. GPT-6.2 Sol Ultrafast receives your requests, recent context, screenshots and controls. Nearby voices can trigger actions, so stay present."
        }
        return paired ? "Off. Dive can answer questions about what you see, but cannot touch anything."
            : "Off. Connect Dive Touch first to let Dive act."
    }
}

#Preview { LiveConsent(paired: true) { _ in } }
