import AppIntents
import SwiftUI
import WidgetKit

struct StartDiveControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "Dive.Listen") {
            ControlWidgetButton(action: StartListeningControlIntent()) {
                Label("Start Dive", image: "dive.mark")
            }.tint(DivePalette.accent)
        }
        .displayName("Start Dive")
        .description("Open Dive to review Live sharing options.")
    }
}

struct StopDiveControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "Dive.Stop") {
            ControlWidgetButton(action: StopSessionIntent()) {
                Label("Stop Dive", systemImage: "stop.fill")
            }.tint(DivePalette.alert)
        }
        .displayName("Stop Dive")
        .description("Stop listening and cancel the current task. Dive Touch stays available.")
    }
}
