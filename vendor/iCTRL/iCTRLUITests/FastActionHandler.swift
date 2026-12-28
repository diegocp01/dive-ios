// Modified for Dive from OpenMinis/iCTRL 3776b77. See vendor/VENDORED.md.
// Modified by the Stardive project (2026) from OpenMinis/iCTRL: adds the `tap_points` method.
// Every change to this file is described in vendor/VENDORED.md.

import XCTest

/// One immutable display choice per gesture, including every point in a drag.
/// On a foldable the app window can keep reporting the cover's display ID.
struct DivePanel: Equatable {
    let display: UInt?
    let orientation: Int

    static func current(_ springboard: XCUIApplication) -> DivePanel? {
        guard Thread.isMainThread else { return nil }
        let inventory = ForegroundApp.displayInventory()
        let main = TouchSpace.mainDisplay(inventory.map {
            (($0["display_id"] as? NSNumber)?.uintValue, ($0["main"] as? NSNumber)?.boolValue == true)
        })
        var orientation = 0
        _ = ObjCException.catching {
            orientation = (springboard.value(forKey: "interfaceOrientation") as? NSNumber)?.intValue ?? 0
        }
        if inventory.count > 1 {
            guard let main, (1...4).contains(orientation) else { return nil }
            return DivePanel(display: main, orientation: orientation)
        }
        return DivePanel(display: nil, orientation: orientation)
    }

    func point(_ upright: CGPoint, size: CGSize) -> CGPoint {
        guard display != nil else { return upright }
        return TouchSpace.toNative(upright, rotation: TouchSpace.turn(forInterfaceOrientation: orientation), screen: size)
    }

    func record(_ name: String) -> XCSynthesizedEventRecord? {
        if let display {
            guard XCSynthesizedEventRecord.instancesRespond(to: NSSelectorFromString("initWithName:displayID:interfaceOrientation:")) else { return nil }
            return XCSynthesizedEventRecord(name: name, displayID: display, interfaceOrientation: orientation)
        }
        if orientation > 0, XCSynthesizedEventRecord.instancesRespond(to: NSSelectorFromString("initWithName:interfaceOrientation:")) {
            return XCSynthesizedEventRecord(name: name, interfaceOrientation: orientation)
        }
        return XCSynthesizedEventRecord(name: name)
    }
}

class FastActionHandler {
    /// Where the last tap/press landed, for the settle check to watch that
    /// spot as well as the whole screen. Cleared per call by the dispatcher.
    var lastTouchPoint: CGPoint?
    /// The last single tap and when, kept across calls: typing that has to
    /// re-focus a field taps it again there.
    private(set) var lastTap: (point: CGPoint, at: Date)?
    private let app: XCUIApplication
    var panel: DivePanel?
    var screenSize = CGSize.zero

    func routing() -> DivePanel? {
        guard let current = DivePanel.current(app) else { return nil }
        if current.display != nil || panel?.display != nil {
            guard panel == current, screenSize.width > 0, screenSize.height > 0 else { return nil }
        }
        return current
    }

    init(app: XCUIApplication) {
        self.app = app
    }

    /// Taps one after another in a single synthesized record: one round trip
    /// to testmanagerd instead of one per tap, which is most of a tap's cost.
    /// For keys on the on-screen keyboard, so `lastTap` is left alone: it has
    /// to keep pointing at the field.
    func tapSequence(_ points: [CGPoint], gap: TimeInterval = 0.1) -> Bool {
        guard !points.isEmpty else { return true }
        guard let route = routing(), let record = route.record("Key Taps") else { return false }
        for (i, p) in points.enumerated() {
            let t = Double(i) * gap
            let path = XCPointerEventPath(forTouchAt: route.point(p, size: screenSize), offset: t)
            path.pressDown(atOffset: t)
            path.liftUp(atOffset: t + 0.04)
            record.add(path)
        }
        return (try? record.synthesize()) != nil
    }

    /// Stardive addition (vendor/VENDORED.md): records a tap sent through `tapSequence` as the
    /// last tap, as `fastTap` does for its own. Typing that has to re-focus a field taps there.
    func noteTap(at point: CGPoint) {
        lastTouchPoint = point
        lastTap = (point, Date())
    }

    func fastTap(x: Double, y: Double) -> ([String: JSONValue]?, JSONRPCError?) {
        lastTouchPoint = CGPoint(x: x, y: y)
        lastTap = (CGPoint(x: x, y: y), Date())
        guard let route = routing(), let eventRecord = route.record("Fast Tap") else { return (nil, .serverError("Display changed before touch.")) }
        let point = route.point(CGPoint(x: x, y: y), size: screenSize)
        let eventPath = XCPointerEventPath(forTouchAt: point, offset: 0.0)
        eventPath.pressDown(atOffset: 0.0)
        eventPath.liftUp(atOffset: 0.05)
        eventRecord.add(eventPath)

        do {
            try eventRecord.synthesize()
            return (["message": .string("Fast tapped at (\(x), \(y))")], nil)
        } catch {
            return (nil, .serverError("Fast tap failed: \(error.localizedDescription)"))
        }
    }

    /// Two taps back to back, each its own synthesize call and no sleep between.
    /// Spacing is then whatever two IPC round-trips cost — not controlled by us,
    /// which is the whole risk: too slow and the system sees two single taps.
    func fastDoubleTapSeparate(x: Double, y: Double) -> ([String: JSONValue]?, JSONRPCError?) {
        let first = fastTap(x: x, y: y)
        if let err = first.1 { return (nil, err) }
        let second = fastTap(x: x, y: y)
        if let err = second.1 { return (nil, err) }
        return (["message": .string("Fast double tapped at (\(x), \(y)) (two records)")], nil)
    }

    /// Two taps close enough together to read as a double tap.
    ///
    /// Both presses live in ONE event path, so their spacing is set by the
    /// offsets below and nothing else. Sending two separate fastTap calls does
    /// NOT work: each is its own synthesize round-trip, so the real gap is the
    /// sleep plus two IPC hops — past the ~250ms system window, and TikTok read
    /// it as a single tap (the video paused instead of liking).
    func fastDoubleTap(x: Double, y: Double) -> ([String: JSONValue]?, JSONRPCError?) {
        lastTouchPoint = CGPoint(x: x, y: y)
        guard let route = routing(), let eventRecord = route.record("Fast Double Tap") else { return (nil, .serverError("Display changed before touch.")) }
        let point = route.point(CGPoint(x: x, y: y), size: screenSize)
        let eventPath = XCPointerEventPath(forTouchAt: point, offset: 0.0)
        eventPath.pressDown(atOffset: 0.0)
        eventPath.liftUp(atOffset: 0.05)
        eventPath.pressDown(atOffset: 0.12)   // 70ms gap — well inside the window
        eventPath.liftUp(atOffset: 0.17)
        eventRecord.add(eventPath)

        do {
            try eventRecord.synthesize()
            return (["message": .string("Fast double tapped at (\(x), \(y))")], nil)
        } catch {
            return (nil, .serverError("Fast double tap failed: \(error.localizedDescription)"))
        }
    }

    /// Press and hold at a point. Same synthesized path as fastTap, just holding
    /// the touch down for `duration` before lifting, so it never pays the
    /// quiescence wait that XCUICoordinate.press(forDuration:) does.
    func fastLongPress(x: Double, y: Double, duration: Double) -> ([String: JSONValue]?, JSONRPCError?) {
        lastTouchPoint = CGPoint(x: x, y: y)
        guard let route = routing(), let eventRecord = route.record("Fast Long Press") else { return (nil, .serverError("Display changed before touch.")) }
        let point = route.point(CGPoint(x: x, y: y), size: screenSize)
        let eventPath = XCPointerEventPath(forTouchAt: point, offset: 0.0)
        eventPath.pressDown(atOffset: 0.0)
        if route.display != nil {
            eventPath.liftUp(atOffset: duration)
            eventRecord.add(eventPath)
            do { try eventRecord.synthesize(); return (["message": .string("Long pressed")], nil) }
            catch { return (nil, .serverError("Long press unconfirmed.")) }
        }
        // Hold with periodic samples at the SAME point. A path that only presses
        // and lifts carries no events in between, and UIKit's long-press
        // recognizer never sees the touch persist — WeChat opened the chat as if
        // it were a plain tap. Re-stating the position every 100ms keeps the
        // touch alive for the recognizer without moving it (which would cancel).
        var t = 0.1
        while t < duration {
            eventPath.move(to: point, atOffset: t)
            t += 0.1
        }
        eventPath.liftUp(atOffset: duration)
        eventRecord.add(eventPath)

        do {
            try eventRecord.synthesize()
            return (["message": .string("Fast long-pressed at (\(x), \(y)) for \(duration)s")], nil)
        } catch {
            return (nil, .serverError("Fast long press failed: \(error.localizedDescription)"))
        }
    }

    /// `hold`: how long the finger rests at the end before lifting. A finger
    /// that stops before it lifts leaves with no velocity, so the content
    /// stops where the drag ended — no momentum, whatever the drag speed.
    func fastSwipe(fromX: Double, fromY: Double, toX: Double, toY: Double, duration: Double = 0.3,
                   hold: Double = 0.05) -> ([String: JSONValue]?, JSONRPCError?) {
        guard let route = routing(), let eventRecord = route.record("Fast Swipe") else { return (nil, .serverError("Display changed before touch.")) }
        let startPoint = route.point(CGPoint(x: fromX, y: fromY), size: screenSize)
        let endPoint = route.point(CGPoint(x: toX, y: toY), size: screenSize)
        let eventPath = XCPointerEventPath(forTouchAt: startPoint, offset: 0.0)
        eventPath.pressDown(atOffset: 0.0)
        eventPath.move(to: endPoint, atOffset: duration)
        // A long hold gets stationary samples at the end point. Without them,
        // iOS estimates lift-off velocity from the last moving segment and adds
        // momentum however long the finger rested. With them, a fast drag
        // stops where it was aimed.
        if hold >= 0.1 {
            var t = duration + 0.04
            var jitter = 0.3   // identical points may be coalesced away
            while t < duration + hold - 0.01 {
                eventPath.move(to: route.point(CGPoint(x: toX, y: toY + jitter), size: screenSize), atOffset: t)
                jitter = -jitter
                t += 0.04
            }
        }
        eventPath.liftUp(atOffset: duration + hold)
        eventRecord.add(eventPath)

        do {
            try eventRecord.synthesize()
            return (["message": .string("Swiped from (\(Int(fromX)),\(Int(fromY))) to (\(Int(toX)),\(Int(toY))) over \(String(format: "%.2g", duration))s")], nil)
        } catch {
            return (nil, .serverError("Fast swipe failed: \(error.localizedDescription)"))
        }
    }

    func fastTypeText(_ text: String) -> ([String: JSONValue]?, JSONRPCError?) {
        let eventRecord = XCSynthesizedEventRecord(name: "Fast Type")
        let eventPath = XCPointerEventPath(forTextInput: ())
        eventPath.typeText(text, atOffset: 0.0, typingSpeed: 60, shouldRedact: false)
        eventRecord.add(eventPath)

        do {
            try eventRecord.synthesize()
            return (["message": .string("Fast typed: \(text)")], nil)
        } catch {
            return (nil, .serverError("Fast type failed: \(error.localizedDescription)"))
        }
    }
}
