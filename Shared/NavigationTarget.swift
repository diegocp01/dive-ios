import Foundation

/// Shape and semantic checks shared by Dive and Dive Touch. Bounds only
/// identify elements. They are never converted to tap points.
enum NavigationTarget {
    /// A dominant vertical list can be swiped by native identity. Reject
    /// narrow sidebars, offscreen pages and short horizontal carousels.
    static func primaryList(_ frame: CGRect, in window: CGRect) -> Bool {
        let visible = frame.intersection(window)
        guard !visible.isNull, window.width > 0, window.height > 0 else { return false }
        return visible.width > window.width / 2 && visible.height > window.height / 2 &&
            visible.contains(CGPoint(x: frame.midX, y: frame.midY)) &&
            visible.contains(CGPoint(x: window.midX, y: window.midY))
    }

    /// A list may be wrapped by a full-screen horizontal pager. Exclude
    /// wrappers, but never choose between two independent visible lists.
    static func singleList(_ lists: [(index: Int, ancestors: [Int])]) -> Int? {
        let wrappers = Set(lists.flatMap { $0.ancestors })
        let leaves = lists.filter { !wrappers.contains($0.index) }
        return leaves.count == 1 ? leaves[0].index : nil
    }

    /// Accept only XCTest's own hit point. Never use a guessed center.
    static func path(hit: CGPoint, frame: CGRect, window: CGRect, up: Bool?) -> (CGPoint, CGPoint)? {
        let visible = frame.intersection(window)
        guard hit.x.isFinite, hit.y.isFinite, !visible.isNull,
              visible.insetBy(dx: 1, dy: 1).contains(hit) else { return nil }
        guard let up else { return (hit, hit) }
        guard primaryList(frame, in: window) else { return nil }
        let margin = min(48, visible.height * 0.1)
        let space = up ? hit.y - visible.minY : visible.maxY - hit.y
        let travel = min(space - margin, visible.height * 0.4)
        guard travel >= 48 else { return nil }
        let end = CGPoint(x: hit.x, y: hit.y + (up ? -travel : travel))
        guard visible.contains(end) else { return nil }
        return (hit, end)
    }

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
