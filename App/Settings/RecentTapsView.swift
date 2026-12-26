// Modified for Dive from Stardive. See NOTICE.
import SwiftUI

struct RecentTapsView: View {
    @EnvironmentObject private var session: SessionController
    @State private var taps: [String] = []

    var body: some View {
        List {
            if taps.isEmpty {
                ContentUnavailableView("No Recent Taps", systemImage: "hand.tap", description: Text("Taps from this launch appear here."))
                    .listRowBackground(Color.clear)
            } else {
                Section {
                    ForEach(taps.indices, id: \.self) { index in
                        Text(taps[index]).monospacedDigit()
                    }
                } footer: {
                    Text("Newest first. Each attempted tap shows the target, screen coordinates and age of the screen used to choose it. Up to 20 entries stay in memory until the app quits.")
                }
                Button("Clear Tap History", role: .destructive) {
                    session.clearTaps()
                    taps = []
                }
            }
        }
        .navigationTitle("Recent Taps")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { taps = session.recentTaps }
    }
}
