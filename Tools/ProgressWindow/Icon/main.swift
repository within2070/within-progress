import AppKit

// Finder icon for this accessory. The check and arc match the floating strip.
func render(_ pixels:Int, _ url:URL) throws {
    let rep=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:pixels,pixelsHigh:pixels,bitsPerSample:8,
        samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    let graphics=NSGraphicsContext(bitmapImageRep:rep)!
    let c=graphics.cgContext
    let s=CGFloat(pixels)/128
    c.scaleBy(x:s,y:s)
    NSGraphicsContext.current=graphics
    c.saveGState()
    let square=NSBezierPath(roundedRect:CGRect(x:11,y:11,width:106,height:106),xRadius:25,yRadius:25)
    let deep=NSColor(srgbRed:0.015,green:0.34,blue:0.28,alpha:1)
    let green=NSColor(srgbRed:0.035,green:0.68,blue:0.49,alpha:1)
    c.setShadow(offset:CGSize(width:0,height:-s*2),blur:s*3,color:NSColor.black.withAlphaComponent(0.24).cgColor)
    deep.setFill();square.fill()
    c.restoreGState()
    NSGradient(starting:deep,ending:green)?.draw(in:square,angle:75)
    let ring=NSBezierPath(ovalIn:NSRect(x:30,y:30,width:68,height:68))
    ring.lineWidth=8
    NSColor.white.withAlphaComponent(0.27).setStroke();ring.stroke()
    let arc=NSBezierPath()
    arc.appendArc(withCenter:CGPoint(x:64,y:64),radius:34,startAngle:90,endAngle:166,clockwise:true)
    arc.lineWidth=8;arc.lineCapStyle = .round;NSColor.white.setStroke();arc.stroke()
    let tick=NSBezierPath()
    tick.move(to:NSPoint(x:49,y:63));tick.line(to:NSPoint(x:60,y:52));tick.line(to:NSPoint(x:80,y:75))
    tick.lineJoinStyle = .round;tick.lineCapStyle = .round;tick.lineWidth=8;tick.stroke()
    NSGraphicsContext.current=nil
    try rep.representation(using:.png,properties:[:])!.write(to:url)
}
let folder=URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
for point in [16,32,128,256,512] {
    for factor in 1...2 {
        let suffix=factor==2 ? "@2x":""
        try render(point*factor,folder.appendingPathComponent("icon_\(point)x\(point)\(suffix).png"))
    }
}
