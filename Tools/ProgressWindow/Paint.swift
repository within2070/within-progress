import AppKit

// Shared by the two panels and the off-screen rendering tests. Coordinates are flipped.
@MainActor
struct Paint {
    let surface, text, muted, subtle, empty, separator, high, mark, soft, warning, alarm: NSColor
    init(dark: Bool) {
        func c(_ light: Int, _ deep: Int) -> NSColor {
            let x = dark ? deep : light
            return NSColor(srgbRed: CGFloat(x>>16)/255, green: CGFloat((x>>8)&255)/255,
                           blue: CGFloat(x&255)/255, alpha:1)
        }
        surface=c(0xFFFFFF,0x232526)
        text=c(0x1F2528,0xF0F3F3)
        muted=c(0x5C6568,0xB5BDBD)
        subtle=c(0xF3F6F5,0x303435)
        empty=c(0xABB6B7,0x7A8586)
        separator=c(0xDFE5E3,0x44494B)
        high=c(0x088061,0x64DDB6)
        mark=c(0xFFFFFF,0x112F25)
        soft=c(0xE6F5EE,0x1D4539)
        warning=c(0x935407,0xF6C37C)
        alarm=c(0xFFF1D9,0x463822)
    }
    init(_ view:NSView) {
        self.init(dark:view.effectiveAppearance.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua)
    }
    func font(_ n:CGFloat,_ weight:NSFont.Weight = .regular) -> NSFont {
        .systemFont(ofSize:n,weight:weight)
    }
    func number(_ n:CGFloat,_ weight:NSFont.Weight = .medium) -> NSFont {
        .monospacedDigitSystemFont(ofSize:n,weight:weight)
    }
    func box(_ rect:NSRect,_ radius:CGFloat,_ fill:NSColor,edge:NSColor?=nil) {
        let p=NSBezierPath(roundedRect:rect.insetBy(dx:0.5,dy:0.5),xRadius:radius,yRadius:radius)
        fill.setFill();p.fill()
        if let edge { edge.setStroke();p.lineWidth=0.8;p.stroke() }
    }
    func line(_ a:NSPoint,_ b:NSPoint,_ color:NSColor,width:CGFloat=0.8) {
        let p=NSBezierPath();p.move(to:a);p.line(to:b)
        p.lineWidth=width;p.lineCapStyle = .round
        color.setStroke();p.stroke()
    }
    func dot(_ x:CGFloat,_ y:CGFloat,_ r:CGFloat,_ color:NSColor) {
        color.setFill();NSBezierPath(ovalIn:NSRect(x:x-r,y:y-r,width:2*r,height:2*r)).fill()
    }
    func label(_ string:String, _ rect:NSRect, _ face:NSFont, _ color:NSColor,
               _ align:NSTextAlignment = .left) {
        PanelText.label(string,in:rect,font:face,color:color,align:align)
    }
    func circle(_ rect:NSRect, checked:Bool, focused:Bool=false) {
        if checked {
            high.setFill(); NSBezierPath(ovalIn:rect).fill()
            let tick=NSBezierPath()
            let d=rect.width
            tick.move(to:NSPoint(x:rect.minX+d*0.26,y:rect.minY+d*0.52))
            tick.line(to:NSPoint(x:rect.minX+d*0.43,y:rect.minY+d*0.69))
            tick.line(to:NSPoint(x:rect.minX+d*0.76,y:rect.minY+d*0.34))
            tick.lineCapStyle = .round; tick.lineJoinStyle = .round
            tick.lineWidth=max(1.25,d*0.12);mark.setStroke();tick.stroke()
        } else {
            let weight=min(3,max(1.05,rect.width*0.10))
            let outline=NSBezierPath(ovalIn:rect.insetBy(dx:weight/2,dy:weight/2))
            outline.lineWidth=weight
            (focused ? high:empty).setStroke();outline.stroke()
        }
        if focused {
            let border=NSBezierPath(ovalIn:rect.insetBy(dx:-0.7,dy:-0.7))
            border.lineWidth=0.85;text.setStroke();border.stroke()
        }
    }
    func chip(_ state:String,at origin:NSPoint) -> CGFloat {
        let f=font(11,.semibold)
        let w=PanelText.measure(state,f)+13
        let r=CGRect(x:origin.x, y:origin.y-10,width:w,height:20)
        let held=["暂停","已暂停","待确认","待开始","未开始","阻塞","受阻","已停止","已中止"].contains(state)
        box(r,6,held ? alarm:soft);label(state,r,f,held ? warning:high,.center)
        return r.maxX+7
    }
    func layout(_ size:CGSize, project:String, pinned:Bool, note:ProgressNote?,
                diameter:CGFloat=CGFloat(StripDimensions.standard.diameter))->StripLayout {
        let title=PanelText.measure(project,font(12.5,.semibold))+(pinned ? 19:5)
        let total=note?.total ?? 0
        let maxCount=PanelText.measure("\(total)/\(total)",number(11,.regular))
        return StripLayout(size,projectWidth:title,total:note?.circleCount ?? 0,
                           grouped:note?.grouped ?? false,diameter:diameter,numberWidth:max(47,maxCount+4))
    }
    func fittedSize(_ dimensions:StripDimensions,available:CGSize,project:String,pinned:Bool,
                    note:ProgressNote?)->CGSize {
        let minimum=min(dimensions.size.height,available.height)
        guard let note else {return CGSize(width:min(dimensions.size.width,available.width),height:minimum)}
        return layout(dimensions.size,project:project,pinned:pinned,note:note,
                      diameter:CGFloat(dimensions.diameter)).fittedSize
    }
    func stageRing(_ rect:CGRect, progress:Completion, focused:Bool=false) {
        if progress.complete {circle(rect,checked:true,focused:focused);return}
        let weight=min(2.6,max(1.55,rect.width*0.096))
        let inset=weight/2+0.3
        let track=NSBezierPath(ovalIn:rect.insetBy(dx:inset,dy:inset))
        track.lineWidth=weight
        (focused ? soft:surface).setFill();track.fill()
        (progress.done>0 ? separator:empty.withAlphaComponent(0.75)).setStroke();track.stroke()
        if progress.done>0 {
            let part=NSBezierPath()
            part.appendArc(withCenter:CGPoint(x:rect.midX,y:rect.midY),radius:rect.width/2-inset,
                           startAngle:-90,endAngle:-90+360*progress.fraction,clockwise:false)
            part.lineWidth=weight;part.lineCapStyle = .round;high.setStroke();part.stroke()
        }
        let font=number(min(10,rect.width*0.33),.semibold)
        if rect.width>=23 && PanelText.measure(progress.compact,font)<=rect.width-2*inset-1 {
            label(progress.compact,rect,font,progress.done>0 ? text:muted,.center)
        }
        if focused {
            let border=NSBezierPath(ovalIn:rect.insetBy(dx:-0.8,dy:-0.8))
            border.lineWidth=0.85;text.setStroke();border.stroke()
        }
    }
    private func numbers(_ note:ProgressNote,_ layout:StripLayout) {
        let region=layout.numeric
        let title=CGRect(x:region.minX,y:region.midY-15,width:region.width,height:18)
        label(note.percentage,title,number(12.5,.semibold),high,.center)
        label("\(note.done)/\(note.total)",CGRect(x:region.minX,y:region.midY+1,width:region.width,height:14),
              number(11,.regular),muted,.center)
    }
    func pin(_ x:CGFloat,_ y:CGFloat) {
        let p=NSBezierPath()
        p.move(to:CGPoint(x:x-3,y:y-5));p.line(to:CGPoint(x:x+3,y:y-5))
        p.line(to:CGPoint(x:x+2,y:y-4));p.line(to:CGPoint(x:x+2,y:y-1))
        p.line(to:CGPoint(x:x+4,y:y+1.5));p.line(to:CGPoint(x:x-4,y:y+1.5))
        p.line(to:CGPoint(x:x-2,y:y-1));p.line(to:CGPoint(x:x-2,y:y-4));p.close()
        high.setFill();p.fill()
        line(CGPoint(x:x,y:y+1),CGPoint(x:x,y:y+5),high,width:1.5)
    }
    func strip(_ size:CGSize, reading:Reading, goal:Bool, locked:Bool, hoveringMenu:Bool=false,
               project:String="项目进度",pinned:Bool=false,focus:Int?=nil,
               diameter:CGFloat=CGFloat(StripDimensions.standard.diameter)) {
        let bounds=CGRect(origin:.zero,size:size)
        let m=layout(size,project:project,pinned:pinned,note:goal ? nil:reading.note,diameter:diameter)
        let y=bounds.midY
        box(bounds,min(16,y-2),surface,edge:separator)
        if locked {
            let x=m.grip.midX+1
            let r=CGRect(x:x-3.6,y:y-0.5,width:7.2,height:6.2)
            box(r,1.8,muted)
            let arc=NSBezierPath()
            arc.appendArc(withCenter:CGPoint(x:x,y:y-1),radius:2.2,startAngle:180,endAngle:360,clockwise:false)
            arc.lineWidth=1.3;muted.setStroke();arc.stroke()
        } else {
            for x in [m.grip.midX-0.8,m.grip.midX+3.2] {
                for dy:CGFloat in [-4,0,4] {dot(x,y+dy,1,empty)}
            }
        }
        var labelFrame=m.label
        if pinned {
            pin(m.label.minX+6,y)
            labelFrame.origin.x += 14;labelFrame.size.width -= 14
        }
        label(project,labelFrame,font(12.5,.semibold),text,.center)
        if let note=reading.note {
            if goal {
                let x=chip(note.state,at:CGPoint(x:m.body.minX+1,y:y))
                label(note.goal,CGRect(x:x,y:0,width:m.body.maxX-x,height:size.height),
                      font(12.5,.medium),text)
            } else {
                let marks=note.circles
                for (index,rect) in m.grid.cells() where marks.indices.contains(index) {
                    if note.grouped {stageRing(rect,progress:marks[index],focused:focus==index)}
                    else {circle(rect,checked:marks[index].complete,focused:focus==index)}
                }
                numbers(note,m)
            }
        } else {
            label(reading.message,m.body.insetBy(dx:6,dy:0),font(12,.medium),warning)
        }
        if hoveringMenu { box(m.menu.insetBy(dx:4,dy:(size.height-24)/2),8,subtle) }
        for dx:CGFloat in [-4,0,4] {dot(m.menu.midX+dx,y,1.15,muted)}
    }

    static let headerHeight:CGFloat=96
    static let footerHeight:CGFloat=34
    func details(_ bounds:CGRect,note:ProgressNote,locked:Bool,project:String="项目进度",pinned:Bool=false) {
        box(bounds,16,surface,edge:separator)
        let w=bounds.width
        let trailing=CGRect(x:w-37,y:8,width:26,height:26)
        if pinned {pin(22,22)}
        let titleX:CGFloat=pinned ? 34:17
        label(project,CGRect(x:titleX,y:10,width:w-titleX-180,height:24),font(15,.semibold),text)
        label("\(note.done) / \(note.total) 已验",CGRect(x:w-174,y:10,width:125,height:24),number(12),muted,.right)
        box(trailing,8,subtle)
        for sign:CGFloat in [-1,1] {
            line(CGPoint(x:trailing.midX-3.4,y:trailing.midY-sign*3.4),
                 CGPoint(x:trailing.midX+3.4,y:trailing.midY+sign*3.4),muted,width:1.35)
        }
        let start=chip(note.state,at:CGPoint(x:16,y:53))
        let h=PanelText.paragraph(note.goal,in:CGRect(x:start,y:42,width:w-start-17,height:42),font:font(13,.medium),color:text)
        if h<=21, !note.next.isEmpty {
            let next=note.next.prefix { $0 != "。" }
            label("下一步 · "+next,CGRect(x:17,y:65,width:w-34,height:21),font(11.5),muted)
        }
        let base=bounds.maxY-Paint.footerHeight
        line(CGPoint(x:1,y:base),CGPoint(x:w-1,y:base),separator)
        label(locked ? "清单已固定 · 点条目展开":(note.grouped ? "一圈一个阶段 · 悬停定位":"一圈一项 · 点击条目展开"),
              CGRect(x:17,y:base,width:w-193,height:Paint.footerHeight),font(11),muted)
        label(note.stamp.isEmpty ? "PROGRESS.md" : note.stamp,
              CGRect(x:w-185,y:base,width:167,height:Paint.footerHeight),number(11,.regular),muted,.right)
    }
    func heading(_ group:Stage,_ bounds:CGRect,targeted:Bool=false) {
        (targeted ? soft:subtle).setFill();bounds.fill()
        let p=group.progress
        let summary="\(p.done) / \(p.total) · \(p.percentage)"
        let n=number(11.5),right=PanelText.measure(summary,n)+44
        label(group.name,CGRect(x:16,y:0,width:bounds.width-right,height:bounds.height),
              font(12,.semibold),targeted ? high:text)
        label(summary,bounds.insetBy(dx:17,dy:0),n,targeted ? high:muted,.right)
    }
    func entry(_ item:Entry, in bounds:CGRect,open:Bool,hot:Bool,targeted:Bool=false) {
        if targeted || hot || open { box(bounds.insetBy(dx:6,dy:1),7,targeted ? soft:subtle) }
        let w=bounds.width
        circle(CGRect(x:17,y:11,width:13,height:13),checked:item.done)
        PanelText.code(item.id,in:CGRect(x:39,y:0,width:50,height:35),color:muted)
        let x:CGFloat=item.id.isEmpty ? 39:90
        label(item.title,CGRect(x:x,y:0,width:w-x-34,height:35),font(12.5),text)
        let cx=w-21.5
        let left=open ? CGPoint(x:cx-3,y:16):CGPoint(x:cx-1.5,y:14)
        let tip=open ? CGPoint(x:cx,y:19):CGPoint(x:cx+1.5,y:17.5)
        let right=open ? CGPoint(x:cx+3,y:16):CGPoint(x:cx-1.5,y:21)
        line(left,tip,empty,width:1.4);line(tip,right,empty,width:1.4)
        if open {
            PanelText.paragraph(item.label,in:CGRect(x:39,y:35,width:w-61,height:bounds.height-40),font:font(12),color:muted)
        }
    }
    func height(_ item:Entry,width:CGFloat) -> CGFloat {
        let measure=CGRect(x:0,y:0,width:max(1,width-61),height:.greatestFiniteMagnitude)
        return PanelText.paragraph(item.label,in:measure,font:font(12),color:muted,paint:false)+47
    }
}
