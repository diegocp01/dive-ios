import AppKit
let rep = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:1024,pixelsHigh:1024,bitsPerSample:8,samplesPerPixel:3,hasAlpha:false,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:32)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:rep)!
let bg = NSGradient(starting:NSColor(srgbRed:0.02,green:0.04,blue:0.11,alpha:1),ending:NSColor(srgbRed:0.03,green:0.29,blue:0.34,alpha:1))!
bg.draw(in:NSMakeRect(0,0,1024,1024),angle:75)
let line = NSColor(srgbRed:0.46,green:1,blue:0.83,alpha:1)
line.withAlphaComponent(0.28).setStroke()
for r in [366,406] as [CGFloat] {
 let circle=NSBezierPath(ovalIn:NSMakeRect(512-r,512-r,r*2,r*2))
 circle.lineWidth=6
 circle.stroke()
}
let grad=NSGradient(starting:line,ending:.white)!
for (i,h) in ([106,230,385,218,450,284,124] as [CGFloat]).enumerated(){
 grad.draw(in:NSBezierPath(roundedRect:NSMakeRect(212+CGFloat(i)*90,512-h/2,60,h),xRadius:30,yRadius:30),angle:90)
}
try rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"App/Assets.xcassets/AppIcon.appiconset/Dive.png"))
