import AppKit

// Documentation uses the same renderer as the shipping app, with fictional data.
// Run from the repository root. This code never reads a project note or a screenshot.
@main @MainActor
struct GuidePreview {
    static let project="MD 编辑器"
    static func tile(_ ctx:CGContext,x:CGFloat,y:CGFloat,shaded:Bool=false,body:()->Void){
        ctx.saveGState()
        ctx.translateBy(x:x,y:y)
        if shaded{
            ctx.setShadow(offset:CGSize(width:0,height:3),blur:8,
                          color:NSColor(srgbRed:0.02,green:0.17,blue:0.12,alpha:0.085).cgColor)
        }
        body()
        ctx.restoreGState()
    }
    static func cursor(_ ctx:CGContext,_ p:CGPoint){
        tile(ctx,x:p.x,y:p.y,shaded:true){
            let arrow=NSBezierPath()
            arrow.move(to:.zero)
            for pt in [CGPoint(x:1,y:24),CGPoint(x:7.1,y:18.5),CGPoint(x:11.3,y:27.4),
                       CGPoint(x:16.1,y:25),CGPoint(x:11.9,y:16.3),CGPoint(x:20.5,y:15.4)]{arrow.line(to:pt)}
            arrow.close();arrow.lineJoinStyle = .round
            NSColor(white:0.105,alpha:1).setFill();arrow.fill()
            NSColor.white.setStroke();arrow.lineWidth=1.6;arrow.stroke()
        }
    }
    static func render(_ name:String,dark:Bool,height:Int,directory:URL,body:(Paint,CGContext)->Void)throws{
        let scale=2,width=960
        let rep=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:width*scale,pixelsHigh:height*scale,
            bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        let g=NSGraphicsContext(bitmapImageRep:rep)!
        let c=g.cgContext
        c.translateBy(x:0,y:CGFloat(height*scale))
        c.scaleBy(x:CGFloat(scale),y:-CGFloat(scale))
        NSGraphicsContext.current=NSGraphicsContext(cgContext:c,flipped:true)
        let fill=dark ? NSColor(srgbRed:0.076,green:0.11,blue:0.104,alpha:1):NSColor(srgbRed:0.945,green:0.968,blue:0.96,alpha:1)
        fill.setFill()
        CGRect(x:0,y:0,width:width,height:height).fill()
        body(Paint(dark:dark),c)
        NSGraphicsContext.current=nil
        let filename=name+(dark ? "-dark.png":"-light.png")
        try rep.representation(using:.png,properties:[:])!.write(to:directory.appendingPathComponent(filename))
    }
    static func main()throws{
        _=NSApplication.shared.setActivationPolicy(.prohibited)
        let input=try Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[2]))
        let data=try JSONDecoder().decode(ProgressNote.self,from:input)
        precondition(data.valid && data.total==8 && data.done==5)
        precondition(data.groups.count==2 && data.groups[0].items.count==4)
        precondition(data.groups[0].items[3].id=="A04" && !data.groups[0].items[3].done)
        precondition(data.goal==data.groups[0].items[3].title)
        let dir=URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
        let content=OrbitContent(project:project,reading:.ready(data))
        for dark in [false,true]{
            try render("guide",dark:dark,height:366,directory:dir){ink,ctx in
                let actions=["看总进度","悬停在主圈上","移到第 4 圈"]
                let hints=["8 项中已有 5 项通过验收","每个小目标对应一个圆","查看任务名称，点击定位清单"]
                for i in 0..<3{
                    let x=CGFloat(i)*320+160
                    if i>0{ink.line(CGPoint(x:x-160,y:34),CGPoint(x:x-160,y:333),ink.separator)}
                    let title=actions[i]
                    let face=ink.font(19,.semibold)
                    let left=x-(PanelText.measure(title,face)+39)/2
                    ink.box(CGRect(x:left,y:20,width:29,height:25),8,ink.soft)
                    ink.label("0\(i+1)",CGRect(x:left,y:20,width:29,height:25),ink.number(13,.bold),ink.high,.center)
                    ink.label(title,CGRect(x:left+39,y:16,width:235,height:33),face,ink.text)
                    let layout=OrbitLayout(center:CGPoint(x:450,y:350),diameter:138,
                        count:i==0 ? 0:content.tasks.count,in:CGRect(x:0,y:0,width:900,height:700))
                    let tx=x-layout.localHub.midX, ty=183-layout.localHub.midY
                    tile(ctx,x:tx,y:ty){
                        ink.orbit(layout,content:content,highlight:i==2 ? 3:nil)
                        if i==1{cursor(ctx,CGPoint(x:layout.localHub.midX+40,y:layout.localHub.midY+31))}
                        if i==2{
                            let r=layout.local(layout.steps[3])
                            cursor(ctx,CGPoint(x:r.midX+7,y:r.midY+5))
                        }
                    }
                    ink.label(hints[i],CGRect(x:x-154,y:316,width:308,height:32),ink.font(15,.medium),ink.muted,.center)
                }
            }
            try render("checklist",dark:dark,height:548,directory:dir){ink,ctx in
                @MainActor func caption(_ y:CGFloat,_ a:String,_ b:String){
                    ink.label(a,CGRect(x:42,y:y,width:370,height:30),ink.font(20,.semibold),ink.text)
                    ink.label(b,CGRect(x:42,y:y+34,width:392,height:28),ink.font(15),ink.muted)
                }
                caption(40,"长条进度","查看完成比例和各项状态。")
                caption(212,"当前小目标","只看眼下正在进行的任务。")
                caption(380,"点击小圈，查看验收条件","右侧清单会定位到相应的小目标。")
                let dim=StripDimensions(length:380,height:48,diameter:18)!
                let size=ink.fittedSize(dim,available:CGSize(width:410,height:520),project:project,pinned:false,note:data)
                precondition(size.width<405)
                tile(ctx,x:42,y:117){
                    ink.strip(size,reading:.ready(data),goal:false,locked:false,project:project,pinned:false,focus:3,diameter:18)
                }
                tile(ctx,x:42,y:289){
                    ink.strip(CGSize(width:380,height:48),reading:.ready(data),goal:true,locked:false,project:project)
                }
                ink.line(CGPoint(x:42,y:188),CGPoint(x:410,y:188),ink.separator)
                ink.line(CGPoint(x:42,y:359),CGPoint(x:410,y:359),ink.separator)
                ink.dot(49,473,6,ink.high)
                ink.label("已完成",CGRect(x:65,y:460,width:94,height:26),ink.font(14,.medium),ink.muted)
                ink.circle(CGRect(x:165,y:466,width:14,height:14),checked:false)
                ink.label("待完成",CGRect(x:190,y:460,width:130,height:26),ink.font(14,.medium),ink.muted)
                let width:CGFloat=478
                let expandedHeight=ink.height(data.groups[0].items[3],width:width-2)
                let height=Paint.headerHeight+2*31+7*35+expandedHeight+Paint.footerHeight
                precondition(height<=524)
                tile(ctx,x:453,y:(548-height)/2){
                    ink.details(CGRect(x:0,y:0,width:width,height:height),note:data,locked:false,project:project)
                    var top=Paint.headerHeight
                    for (index,group) in data.groups.enumerated(){
                        tile(ctx,x:1,y:top){ink.heading(group,CGRect(x:0,y:0,width:width-2,height:31))}
                        top+=31
                        for (row,entry) in group.items.enumerated(){
                            let open=index==0 && row==3
                            let h:CGFloat=open ? expandedHeight:35
                            tile(ctx,x:1,y:top){
                                ink.entry(entry,in:CGRect(x:0,y:0,width:width-2,height:h),open:open,hot:false,targeted:open)
                            }
                            top+=h
                        }
                    }
                }
            }
        }
    }
}
