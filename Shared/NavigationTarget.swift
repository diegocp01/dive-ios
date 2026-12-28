import Foundation

/// Shape and semantic checks shared by Dive and Dive Touch. Bounds only
/// identify elements. They are never converted to tap points.
enum NavigationTarget {
    static func compact(_ frame: CGRect) -> Bool {
        frame.minX.isFinite && frame.minY.isFinite && frame.minX >= 0 && frame.minY >= 0 &&
            (18...140).contains(frame.size.width) && (18...100).contains(frame.size.height)
    }

    /// Some controls expose a named container with an icon button inside.
    /// Only consider a single centered, identifier-backed descendant that
    /// repeats the parent name. Never substitute a nearby sibling.
    static func matchesIcon(in parent: CGRect, label: String, child: CGRect, identifier: String) -> Bool {
        guard compact(parent), compact(child), parent.contains(child),
              child.width < parent.width, child.height < parent.height,
              child.contains(CGPoint(x: parent.midX, y: parent.midY)) else { return false }
        let name = label.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).joined()
        guard (3...100).contains(name.count), identifier.utf8.count <= 256 else { return false }
        let split = identifier.replacingOccurrences(of: "([a-z])([A-Z])", with: "$1 $2", options: .regularExpression)
        let parts = split.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        let decorations: Set<Substring> = ["button", "tab", "icon", "item", "bar", "toolbar", "navigation", "image"]
        // Preserve the complete name. Extra verbs or qualifiers make a
        // different action, even if the identifier includes the same noun.
        for start in parts.indices {
            guard parts[..<start].allSatisfy(decorations.contains) else { break }
            var candidate = ""
            for end in start..<parts.count {
                candidate += parts[end]
                if candidate.count > name.count { break }
                if candidate == name, parts[(end + 1)...].allSatisfy(decorations.contains) { return true }
            }
        }
        return false
    }
}
