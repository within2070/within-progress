import AppKit

@main @MainActor struct OrbitPaintTests {
    static func sample(_ count:Int,_ name:String) -> OrbitContent {
        let groups=(0..<2).map { g in
            Stage(name:"同名",items:(0..<(count/2+g*(count%2))).map {
                Entry(id:"",label:"核对第 \($0+1) 项的完成情况",done:($0+g)%3 != 1)
            })
        }
        let note=ProgressNote(total:count,done:groups.reduce(0){$0+$1.count},stamp:"",state:"进行中",
                              goal:"核对项目进度",task:"",next:"",blocker:"",groups:groups)
        let result=OrbitContent(project:name,reading:.ready(note))
        precondition(result.tasks.count==count && result.tasks==groups.flatMap(\.items))
        precondition(result.tasks.filter(\.done).count==note.done)
        return result
    }

    static func main() throws {
        _=NSApplication.shared.setActivationPolicy(.prohibited)
        let dims=CGSize(width:960,height:595)
        for dark in [false,true] {
            let rep=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:Int(dims.width),pixelsHigh:Int(dims.height),
                bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
            let ctx=NSGraphicsContext(bitmapImageRep:rep)!.cgContext
            ctx.translateBy(x:0,y:dims.height)
            ctx.scaleBy(x:1,y:-1)
            NSGraphicsContext.current=NSGraphicsContext(cgContext:ctx,flipped:true)
            NSColor(white:dark ? 0.09:0.93,alpha:1).setFill()
            CGRect(origin:.zero,size:dims).fill()
            let ink=Paint(dark:dark)
            func example(_ data:OrbitContent,_ target:CGPoint,_ anchor:CGPoint,_ expanded:Bool,_ focus:Int?=nil) {
                let layout=OrbitLayout(center:anchor,diameter:124,count:expanded ? data.tasks.count:0,
                                      in:CGRect(x:0,y:0,width:900,height:700))
                ctx.saveGState()
                let x=target.x-layout.localHub.midX,y=target.y-layout.localHub.midY
                ctx.translateBy(x:x,y:y)
                ink.orbit(layout,content:data,highlight:focus)
                ctx.restoreGState()
                if expanded && focus==nil {
                    for (i,r) in layout.steps.enumerated() {
                        let p=layout.local(r)
                        // Sample the disc area rather than a single pixel, since a
                        // white digit or tick may cover any one point in a dense ring.
                        var green=0
                        for dx in [-0.29,0,0.29] {
                            for dy in [-0.22,0,0.22] {
                                let px=Int(x+p.midX+p.width*dx),py=Int(y+p.midY+p.height*dy)
                                let c=rep.colorAt(x:px,y:py)!.usingColorSpace(.sRGB)!
                                if c.greenComponent-c.redComponent>0.16 {green+=1}
                            }
                        }
                        precondition((green>=2)==data.tasks[i].done,"marker \(i) mismatch")
                    }
                }
            }
            let center=CGPoint(x:450,y:350)
            for point in [center,CGPoint(x:450,y:700),CGPoint(x:900,y:700)] {
                example(sample(120,"多阶段项目"),CGPoint(x:440,y:248),point,true)
                NSColor(white:dark ? 0.09:0.93,alpha:1).setFill()
                CGRect(origin:.zero,size:dims).fill()
            }
            example(.sample,CGPoint(x:157,y:161),center,false)
            example(.sample,CGPoint(x:475,y:161),center,true)
            example(.sample,CGPoint(x:790,y:161),center,true,3)
            example(sample(21,"Markdown 编辑器"),CGPoint(x:155,y:470),center,true)
            example(sample(16,"项目进度"),CGPoint(x:476,y:389),CGPoint(x:450,y:700),true)
            example(sample(20,"项目进度"),CGPoint(x:866,y:389),CGPoint(x:900,y:700),true)
            NSGraphicsContext.current=nil
            if CommandLine.arguments.count>1 {
                let path=URL(fileURLWithPath:CommandLine.arguments[1]).appendingPathComponent(dark ? "orbit-dark.png":"orbit-light.png")
                try rep.representation(using:.png,properties:[:])!.write(to:path)
            }
        }
        print("PASS · per-task order and completion color, hover, corner and edge rendering in two themes")
    }
}
