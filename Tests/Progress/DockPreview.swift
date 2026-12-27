import AppKit

// Off-screen concept renders. No running app, preferences or actual Dock items are touched.
@main @MainActor
struct DockPreview {
    static let w:CGFloat=780, h:CGFloat=335, gutter:CGFloat=6
    static let ink=Paint(dark:false)
    static let screens=CGRect(x:0,y:0,width:w,height:h)
    static let demo=OrbitContent(project:"MD 编辑器",reading:OrbitContent.sample.reading)
    static let desktop=NSImage(contentsOfFile:CommandLine.arguments[1]+"/background.png")!
    static let apps=["/System/Library/CoreServices/Finder.app","/Applications/Safari.app",
                     "/System/Applications/Music.app","/Applications/ChatGPT.app","/System/Applications/Notes.app"]
    static let images=zip(apps,["Finder","AppIcon","AppIcon","electron","AppIcon"]).map { path,name in
        NSImage(contentsOfFile:path+"/Contents/Resources/"+name+".icns")!
    }
    static let trash=NSImage(contentsOfFile:"/System/Library/CoreServices/Dock.app/Contents/Resources/trashempty@2x.png")!

    static func drawShadow(_ block:()->Void) {
        NSGraphicsContext.saveGraphicsState()
        let shadow=NSShadow()
        shadow.shadowColor=NSColor(calibratedWhite:0,alpha:0.25)
        shadow.shadowBlurRadius=8
        shadow.shadowOffset=NSSize(width:0,height:-3)
        shadow.set()
        block()
        NSGraphicsContext.restoreGraphicsState()
    }
    static func wallpaper() {
        let crop=CGRect(x:0,y:desktop.size.height*0.13,width:desktop.size.width,
                        height:desktop.size.width*h/w)
        desktop.draw(in:screens,from:crop,operation:.copy,fraction:1,respectFlipped:true,hints:nil)
        NSColor(srgbRed:0.02,green:0.08,blue:0.14,alpha:0.14).setFill()
        screens.fill()
    }
    static func place(_ plan:OrbitLayout,_ ctx:CGContext) {
        let frame=plan.frame
        precondition(screens.contains(frame))
        ctx.saveGState()
        ctx.translateBy(x:frame.minX,y:h-frame.maxY)
        drawShadow {
            ctx.beginTransparencyLayer(auxiliaryInfo:nil)
            ink.orbit(plan,content:demo)
            ctx.endTransparencyLayer()
        }
        ctx.restoreGState()
    }

    static func scene(_ variant:Int,expanded:Bool,ctx:CGContext) {
        wallpaper()
        let tiled=variant==2
        let step:CGFloat=68
        let slots=images.count+(tiled ? 2:1)
        let length=CGFloat(slots)*step+34
        let dock=CGRect(x:(w-length)/2,y:h-94,width:length,height:86)
        let glass=NSBezierPath(roundedRect:dock,xRadius:25,yRadius:25)
        drawShadow {
            NSColor(white:1,alpha:0.38).setFill()
            glass.fill()
        }
        NSColor(white:1,alpha:0.50).setStroke()
        glass.lineWidth=1.25
        glass.stroke()
        let base=dock.minX+9+step/2
        let cy=dock.midY-3
        func app(_ image:NSImage,x:CGFloat,active:Bool) {
            let r=CGRect(x:x-35,y:cy-35,width:70,height:70)
            image.draw(in:r,from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
            if active {ink.dot(x,dock.maxY-6.5,2.35,NSColor(white:0.10,alpha:0.79))}
        }
        for (i,image) in images.enumerated() {
            app(image,x:base+CGFloat(i)*step,active:[0,2,3].contains(i))
        }
        let tileX=base+CGFloat(images.count)*step
        if tiled {
            let icon=OrbitLayout(center:CGPoint(x:tileX,y:h-cy),diameter:58,count:0,in:screens)
            precondition(icon.frame.minX>base+CGFloat(images.count-1)*step+35)
            precondition(dock.contains(CGRect(x:icon.frame.minX,y:h-icon.frame.maxY,width:icon.frame.width,height:icon.frame.height)))
            place(icon,ctx)
            ink.dot(tileX,dock.maxY-6.5,2.35,NSColor(white:0.10,alpha:0.79))
        }
        let last=base+CGFloat(slots-1)*step+16
        ink.line(CGPoint(x:last-42,y:dock.minY+12),CGPoint(x:last-42,y:dock.maxY-12),
                 NSColor(white:0.1,alpha:0.29),width:1)
        app(trash,x:last,active:false)

        let hint=expanded ? (tiled ? "点击图标后":"悬停展开"):"停靠状态"
        let badge=CGRect(x:24,y:20,width:108,height:36)
        ink.box(badge,18,NSColor(srgbRed:0.025,green:0.11,blue:0.19,alpha:0.57),edge:NSColor.white.withAlphaComponent(0.25))
        ink.label(hint,badge,ink.font(15,.medium),.white,.center)
        if tiled && !expanded {return}
        let right=variant==1
        // OrbitLayout uses the bottom-left origin of the screen.
        let safe=right ? CGRect(x:dock.maxX+7,y:6,width:w-dock.maxX-13,height:h-12)
                       : CGRect(x:6,y: h-dock.minY+6,width:w-12,height:dock.minY-12)
        let diameter:CGFloat=right ? 80:112
        let anchor=right ? CGPoint(x:dock.maxX+13+diameter/2,y:h-dock.midY)
                         : CGPoint(x:tiled ? tileX:w/2,y:safe.minY+6+diameter/2)
        let plan=OrbitLayout(center:anchor,diameter:diameter,count:expanded ? demo.tasks.count:0,in:safe)
        precondition(plan.steps.count==(expanded ? 8:0))
        let drawn=CGRect(x:plan.frame.minX,y:h-plan.frame.maxY,width:plan.frame.width,height:plan.frame.height)
        precondition(!drawn.intersects(dock))
        place(plan,ctx)
        print(variant,expanded,plan.hub.width,plan.steps.count,plan.frame)
    }
    static func main() throws {
        _=NSApplication.shared.setActivationPolicy(.prohibited)
        let root=URL(fileURLWithPath:CommandLine.arguments[1])
        for variant in 1...3 {
            let scale:CGFloat=1
            let size=CGSize(width:w*2+gutter,height:h)
            let rep=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:Int(size.width*scale),
                pixelsHigh:Int(size.height*scale),bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,
                isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
            let ctx=NSGraphicsContext(bitmapImageRep:rep)!.cgContext
            ctx.translateBy(x:0,y:h*scale)
            ctx.scaleBy(x:scale,y:-scale)
            NSGraphicsContext.current=NSGraphicsContext(cgContext:ctx,flipped:true)
            NSGraphicsContext.current?.imageInterpolation = .high
            for side in 0..<2 {
                ctx.saveGState()
                ctx.translateBy(x:CGFloat(side)*(w+gutter),y:0)
                ctx.clip(to:screens)
                scene(variant,expanded:side==1,ctx:ctx)
                ctx.restoreGState()
            }
            NSGraphicsContext.current=nil
            try rep.representation(using:.png,properties:[:])!.write(to:root.appendingPathComponent("dock-\(variant).png"))
        }
    }
}
