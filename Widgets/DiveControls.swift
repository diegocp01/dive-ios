import AppIntents
import SwiftUI
import WidgetKit

struct StartDiveControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "Dive.Listen") {
            ControlWidgetButton(action: StartListeningControlIntent()) {
                Label("Start Dive", systemImage: "waveform")
            }.tint(.mint)
        }
        .displayName("Start Dive")
        .description("Start listening after setup. Dive Touch must already be running.")
    }
}

struct StopDiveControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "Dive.Stop") {
            ControlWidgetButton(action: StopSessionIntent()) {
                Label("Stop Dive", systemImage: "stop.fill")
            }.tint(.red)
        }
        .displayName("Stop Dive")
        .description("Stop listening and cancel the current task. Dive Touch stays available.")
    }
}
