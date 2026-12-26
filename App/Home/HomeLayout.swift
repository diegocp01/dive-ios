import SwiftUI

/// Decides how the main screen uses its space from the space itself, never from a device name.
struct HomeLayout: Equatable {
    let size: CGSize
    /// A wide, short window puts the form beside the words. So does a wide one with a snapshot to show.
    let sideBySide: Bool
    let formHeight: CGFloat
    /// With the keyboard up on a short display, the words matter more than the form.
    let showsForm: Bool
    let snapshotHeight: CGFloat
    let margin: CGFloat
    /// Very large type moves everything but the main button into the scrolling part.
    let largeText: Bool
    /// Some displays keep the camera and status down one side, near the top. Centering between
    /// those insets looks wrong, so the column runs under the empty part of that side instead.
    let bleed: EdgeInsets
    /// Without the form, the words sit level with that status and have to stay clear of it.
    let clearance: CGFloat

    init(size: CGSize, insets: EdgeInsets = EdgeInsets(), snapshot: Bool = false, typing: Bool = false, largeText: Bool = false) {
        self.size = size
        self.largeText = largeText
        let wide = size.width >= 600
        sideBySide = (wide && size.width > size.height) || (wide && snapshot)
        margin = wide ? Space.xxxl : Space.xl
        let lopsided = abs(insets.leading - insets.trailing) > Space.l
        bleed = lopsided && !sideBySide ? EdgeInsets(top: 0, leading: -insets.leading, bottom: 0, trailing: -insets.trailing) : EdgeInsets()
        let room = sideBySide ? min(size.width * 0.38, size.height * 0.56) : min(size.width * 0.64, size.height * 0.34)
        var height = min(320, max(72, room))
        if !sideBySide {
            if snapshot { height = min(height, size.height * 0.11) }
            if typing { height = min(height, size.height * 0.22) }
            if largeText { height *= 0.5 }
        }
        formHeight = height
        showsForm = sideBySide || !typing || size.height >= 460
        clearance = lopsided && !showsForm ? max(insets.leading, insets.trailing) - margin : 0
        snapshotHeight = size.height * (sideBySide ? 0.32 : 0.28)
    }
}
