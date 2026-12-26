import SwiftUI

/// The main screen. One form, one sentence, one button. The same view carries a session,
/// so the form never leaves the screen between states.
struct HomeView: View {
    let state: HomeState
    let actions: HomeActions
    @FocusState private var typing: Bool
    @Environment(\.dynamicTypeSize) private var type

    private var mood: DiveMood { state.mood }

    var body: some View {
        GeometryReader { g in
            let layout = HomeLayout(size: g.size, insets: g.safeAreaInsets, snapshot: state.pointer != nil, typing: typing, largeText: type.isAccessibilitySize)
            Group {
                if layout.sideBySide {
                    HStack(spacing: Space.xxl) {
                        form(layout).frame(maxWidth: .infinity)
                        VStack(alignment: .leading, spacing: Space.xl) {
                            // Before a session the words and the button belong together. During one
                            // the stop button keeps its place however long the conversation gets.
                            if state.active { scrolling(centered: false) { words(layout) } } else { words(layout) }
                            controls(layout)
                        }
                        .frame(maxWidth: Space.controls, alignment: .leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.top, 72)
                    .padding(.bottom, state.active ? 0 : 72)
                } else {
                    VStack(spacing: Space.l) {
                        scrolling {
                            VStack(spacing: Space.xl) {
                                if layout.showsForm { form(layout).transition(.opacity) }
                                words(layout).padding(.horizontal, layout.clearance)
                                if layout.largeText { fallback; disclosure }
                            }
                        }
                        .padding(.top, layout.showsForm ? 56 : Space.m)
                        controls(layout)
                    }
                    .padding(layout.bleed)
                }
            }
            .padding(.horizontal, layout.margin)
            .padding(.bottom, Space.l)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .top) { corners.padding(.horizontal, Space.l).padding(.top, Space.xs) }
            .animation(.diveSettle, value: layout)
        }
        .background(DivePalette.paper.ignoresSafeArea())
        .animation(.diveSettle, value: mood)
        .animation(.diveSettle, value: state.active)
        .sensoryFeedback(.impact(weight: .light), trigger: state.running)
    }

    // MARK: - Parts

    private func form(_ layout: HomeLayout) -> some View {
        LivingForm(mood: mood, level: state.audibleLevel)
            .frame(maxWidth: layout.formHeight * 1.35)
            .frame(height: layout.formHeight)
    }

    /// Centers short content and lets long content, large type or the keyboard scroll it.
    private func scrolling(centered: Bool = true, @ViewBuilder _ content: @escaping () -> some View) -> some View {
        GeometryReader { g in
            ScrollView {
                content()
                    .frame(maxWidth: .infinity, minHeight: g.size.height, alignment: centered ? .center : .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
        }
    }

    @ViewBuilder private func words(_ layout: HomeLayout) -> some View {
        VStack(alignment: layout.sideBySide ? .leading : .center, spacing: Space.m) {
            Text(state.title)
                .font(layout.sideBySide ? .diveDisplay : .diveTitle)
                .contentTransition(.opacity)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("status")
            if state.active {
                SessionWords(state: state, alignment: layout.sideBySide ? .leading : .center)
            } else if !state.subtitle.isEmpty {
                Text(state.subtitle).font(layout.sideBySide ? .diveSpeech : .diveBody).foregroundStyle(.secondary)
            }
            if let pointer = state.pointer {
                SnapshotView(pointer: pointer, height: layout.snapshotHeight, dismiss: actions.dismissPointer)
                    .padding(.top, Space.s)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
            notice
        }
        .multilineTextAlignment(layout.sideBySide ? .leading : .center)
        .frame(maxWidth: layout.sideBySide ? .infinity : Space.reading, alignment: layout.sideBySide ? .leading : .center)
        .padding(.vertical, Space.s)
    }

    @ViewBuilder private var notice: some View {
        if !state.problem.isEmpty {
            VStack(spacing: Space.s) {
                Notice(text: state.problem, tone: HomeState.endedNormally(state.problem) ? .note : .problem)
                if !state.active && state.problem.contains("Dive Touch") {
                    Button("How to connect", action: actions.connect).font(.subheadline.weight(.medium)).tint(DivePalette.accent)
                        .frame(minHeight: 44)
                }
            }
            .padding(.top, Space.s)
        }
    }

    private var corners: some View {
        HStack {
            if state.active {
                if state.isLive { SharingMark() }
            } else {
                CornerButton(name: state.paired ? "Dive Touch, paired" : "Dive Touch, not connected", action: actions.connect) {
                    TouchGlyph().frame(width: 22, height: 22).opacity(state.paired ? 1 : 0.4)
                        .overlay(alignment: .topTrailing) {
                            if !state.paired { Circle().fill(DivePalette.attention).frame(width: 7, height: 7).offset(x: 3, y: -2) }
                        }
                }
                .accessibilityIdentifier("dive-touch")
            }
            Spacer()
            if state.active {
                SessionMenu(state: state, forget: actions.forget)
            } else {
                CornerButton(name: "Settings", action: actions.settings) {
                    Image(systemName: "gearshape").font(.system(size: 18, weight: .regular))
                }
                .accessibilityIdentifier("settings")
            }
        }
        .disabled(!state.active && !state.canConfigure)
    }

    private func controls(_ layout: HomeLayout) -> some View {
        VStack(spacing: Space.l) {
            if state.active { sessionControls } else { startControl }
            if layout.sideBySide || !layout.largeText { fallback; disclosure }
        }
        .frame(maxWidth: Space.controls)
    }

    @ViewBuilder private var disclosure: some View {
        if !state.disclosure.isEmpty && !state.offersTalk {
            Text(state.disclosure).font(.diveNote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                .contentTransition(.opacity)
        }
    }

    private var startControl: some View {
        PrimaryButton(title: state.checking ? "Connecting" : LocalizedStringKey(state.entry.title), busy: state.checking, action: actions.startLive)
            .disabled(!state.canConfigure)
            .accessibilityIdentifier("live-button")
    }

    @ViewBuilder private var fallback: some View {
        if state.offersTalk {
            VStack(spacing: 0) {
                Button("Use Talk Instead", action: actions.startTalk)
                    .font(.headline).tint(DivePalette.ink).frame(minHeight: 44)
                    .accessibilityIdentifier("talk-fallback")
                Text(state.talkDisclosure).font(.diveNote).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
        }
    }

    @ViewBuilder private var sessionControls: some View {
        if state.running && !state.isLive {
            Composer(focused: $typing, submit: actions.send)
        }
        if state.speaking {
            Button("Skip Reply", action: actions.skipReply)
                .font(.subheadline.weight(.medium)).tint(DivePalette.ink).frame(minHeight: 44)
        }
        StopButton(title: state.isLive ? "Stop Live" : "Stop Listening", action: actions.stop)
            .disabled(state.stopping)
            .accessibilityIdentifier("stop-button")
    }
}

/// The conversation: what was heard, then what came back.
private struct SessionWords: View {
    let state: HomeState
    let alignment: HorizontalAlignment

    private var hint: String {
        state.isLive ? "Speak normally, here or in any app." : "Leave the app and speak normally. Say “Stop listening” to end."
    }

    var body: some View {
        VStack(alignment: alignment, spacing: Space.m) {
            if state.heard.isEmpty && state.reply.isEmpty {
                if state.running { Text(hint).font(.diveBody).foregroundStyle(.secondary) }
            } else {
                if !state.heard.isEmpty {
                    Text(state.heard).font(.diveBody).foregroundStyle(.secondary)
                        .accessibilityLabel("You said: \(state.heard)")
                }
                if !state.reply.isEmpty && state.reply != state.heard {
                    Text(state.reply).font(.diveSpeech).foregroundStyle(DivePalette.ink)
                        .accessibilityLabel("Dive said: \(state.reply)")
                }
            }
            // While Dive acts, the title already names the step.
            if !state.progress.isEmpty && state.mood != .acting {
                Text(state.progress).font(.diveNote).foregroundStyle(.secondary).contentTransition(.opacity)
            }
        }
        .animation(.diveQuick, value: state.progress)
    }
}

/// The request field, understated until it is used. It owns its draft, so the audio meter
/// redrawing the screen around it never touches what is being typed.
private struct Composer: View {
    var focused: FocusState<Bool>.Binding
    let submit: (String) -> Void
    @State private var text = ""

    private var empty: Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        HStack(spacing: Space.s) {
            TextField("Type instead", text: $text)
                .focused(focused).submitLabel(.send).onSubmit(send)
                .padding(.leading, Space.l)
                .accessibilityIdentifier("composer")
            Button(action: send) {
                Image(systemName: "arrow.up").font(.system(size: 15, weight: .bold))
                    .foregroundStyle(empty ? AnyShapeStyle(.tertiary) : AnyShapeStyle(DivePalette.paper))
                    .frame(width: 32, height: 32)
                    .background(empty ? AnyShapeStyle(.quaternary) : AnyShapeStyle(DivePalette.ink), in: .circle)
                    .frame(width: 44, height: 44)
            }
            .disabled(empty)
            .accessibilityLabel("Send")
        }
        .frame(minHeight: 48)
        .padding(.trailing, Space.xs)
        .glassEffect(.regular.interactive(), in: .capsule)
        .animation(.diveQuick, value: empty)
    }

    private func send() {
        guard !empty else { return }
        submit(text)
        text = ""
        focused.wrappedValue = false
    }
}

/// Says that the screen is being shared for as long as it is.
private struct SharingMark: View {
    var body: some View {
        Label("Sharing", systemImage: "record.circle")
            .font(.subheadline.weight(.medium))
            .foregroundStyle(DivePalette.alert)
            .frame(minHeight: 44)
            .padding(.leading, Space.s)
            .accessibilityLabel("Sharing your screen and microphone")
    }
}

/// Secondary facts and rare commands, out of the way until asked for.
private struct SessionMenu: View {
    let state: HomeState
    let forget: () -> Void

    var body: some View {
        if state.running {
            Menu {
                if !state.timing.isEmpty { Section("Speed") { Text(state.timing) } }
                Section("Models") { Text(ModelStatus.label(online: state.online, running: true, liveActions: state.liveActions)) }
                if canForget { Button("Clear Session Memory", systemImage: "eraser", action: forget) }
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 18)).frame(width: 24, height: 24)
            }
            .buttonStyle(.glass).buttonBorderShape(.circle).controlSize(.large).tint(DivePalette.ink)
            .accessibilityLabel("Session details")
        }
    }

    private var canForget: Bool { state.running && !state.isLive && state.online && state.memory }
}
