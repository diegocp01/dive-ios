import SwiftUI
import UIKit

/// Dive is black and white with one accent, the blue below the waterline. Orange and red
/// appear only when something needs a decision or has gone wrong.
enum DivePalette {
    static let ink = Color.primary
    static let paper = Color(uiColor: .systemBackground)

    static let accent = adaptive(light: (0.169, 0.341, 1.0), dark: (0.420, 0.576, 1.0))
    static let accentDeep = adaptive(light: (0.082, 0.212, 0.788), dark: (0.180, 0.337, 0.957))
    static let attention = adaptive(light: (0.80, 0.40, 0.0), dark: (1.0, 0.66, 0.26))
    static let alert = adaptive(light: (0.80, 0.14, 0.14), dark: (1.0, 0.42, 0.40))

    static func depth(for mood: DiveMood) -> Color {
        switch mood {
        case .confirming: attention
        case .failed: alert
        default: accent
        }
    }

    private static func adaptive(light: (Double, Double, Double), dark: (Double, Double, Double)) -> Color {
        Color(uiColor: UIColor { traits in
            let c = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: c.0, green: c.1, blue: c.2, alpha: 1)
        })
    }
}
