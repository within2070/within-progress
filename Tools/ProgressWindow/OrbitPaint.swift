import AppKit

enum ProgressStyle:String, CaseIterable {
    case orbit, strip
    static let key="progressDisplayStyle"
    static let sizeKey="progressHubDiameter"
    static let range=96...200
    static let defaultSize=124
    static func load(_ prefs:UserDefaults)->Self {
        Self(rawValue:prefs.string(forKey:key) ?? "") ?? .orbit
    }
    static func size(_ prefs:UserDefaults)->Int {
        let size=prefs.integer(forKey:sizeKey)
        return range.contains(size) ? size:defaultSize
    }
}

// Preserve the original order, including duplicate titles and entries without IDs.
struct OrbitContent {
    let project:String
    let reading:Reading
    let tasks:[Entry]
    init(project:String,reading:Reading) {
        self.project=project
        self.reading=reading
        tasks=reading.note?.groups.flatMap(\.items) ?? []
    }
    func description(_ index:Int)->String {
        let task=tasks[index]
        return "第 \(index+1) 项，"+(task.done ? "已完成，":"待完成，")+task.id+" "+task.title
    }
    static let sample = OrbitContent(project:"示例项目",reading:.ready(ProgressNote(
        total:8,done:5,stamp:"",state:"进行中",goal:"核对项目进度",task:"",next:"",blocker:"",
        groups:[Stage(name:"示例",items:(1...8).map {Entry(id:"A0\($0)",label:"核对第 \($0) 项",done:[1,2,3,5,6].contains($0))})])))
}

@MainActor
extension Paint {
    // The title gets two balanced lines at most. Truncation never slices a grapheme.
    private func twoLines(_ title:String,face:NSFont,width:CGFloat,second:CGFloat?=nil)->[String] {
        let string=String(title.prefix(100))
        if PanelText.measure(string,face)<=width {return [string]}
        let chars=Array(string)
        var low=1,high=chars.count
        while low<high {
            let mid=(low+high+1)/2
            if PanelText.measure(String(chars.prefix(mid)),face)<=width {low=mid}
            else {high=mid-1}
        }
        var cut=low
        var best=CGFloat.greatestFiniteMagnitude
        for i in 1...low {
            let a=PanelText.measure(String(chars.prefix(i)),face)
            let b=PanelText.measure(String(chars.dropFirst(i)),face)
            if b>(second ?? width) {continue}
            let space=chars[i-1].isWhitespace || (i<chars.count && chars[i].isWhitespace)
            let splitsWord=i<chars.count && chars[i-1].isASCII && chars[i].isASCII &&
                           chars[i-1].isLetter && chars[i].isLetter
            let score=abs(a-b)+(space ? 0:width*0.18)+(splitsWord ? width:0)
            if score<best {cut=i;best=score}
        }
        return [String(chars.prefix(cut)),String(chars.dropFirst(cut))].map {
            $0.trimmingCharacters(in:.whitespacesAndNewlines)
        }
    }

    private func hub(_ rect:CGRect,content:OrbitContent,highlight:Int?) {
        let d=rect.width, x=rect.midX, y=rect.midY
        let note=content.reading.note
        let scale=d/124
        let stroke=max(3,6.5*scale)
        let outer=NSBezierPath(ovalIn:rect.insetBy(dx:0.5,dy:0.5))
        surface.setFill();outer.fill()
        separator.setStroke();outer.lineWidth=0.8;outer.stroke()
        let radius=d/2-stroke/2-3*scale
        let track=NSBezierPath(ovalIn:CGRect(x:x-radius,y:y-radius,width:2*radius,height:2*radius))
        separator.setStroke();track.lineWidth=stroke;track.stroke()
        if let note,note.done>0 {
            high.setStroke()
            if note.done==note.total {track.stroke()}
            else {
                let path=NSBezierPath()
                path.appendArc(withCenter:CGPoint(x:x,y:y),radius:radius,startAngle:-90,
                               endAngle:-90+360*CGFloat(note.done)/CGFloat(note.total),clockwise:false)
                path.lineWidth=stroke
                path.lineCapStyle = .round
                path.stroke()
            }
        }
        func centered(_ name:String,_ dy:CGFloat,_ width:CGFloat,_ face:NSFont,_ color:NSColor) {
            let h=ceil(face.pointSize*1.6)
            label(name,CGRect(x:x-width*scale/2,y:y+dy*scale-h/2,width:width*scale,height:h),face,color,.center)
        }
        let titleFont=font(12.2*scale,.semibold)
        if let index=highlight,content.tasks.indices.contains(index) {
            let item=content.tasks[index]
            centered(content.project,-29,72,font(10.2*scale,.medium),muted)
            let lines=twoLines(item.title,face:titleFont,width:91*scale)
            for (i,s) in lines.enumerated() {
                centered(s,lines.count>1 ? -10+CGFloat(i)*16:-2,92,titleFont,text)
            }
            let state=item.done ? "已完成":"待完成"
            centered("\(index+1) · "+state,27,76,font(11*scale,.semibold),item.done ? high:muted)
        } else {
            let title=String(content.project.prefix(100))
            let size:CGFloat=PanelText.measure(title,titleFont)>135*scale ? 10.6:12.2
            let nameFace=font(size*scale,.semibold)
            let lines=twoLines(title,face:nameFace,width:79*scale,second:94*scale)
            for (i,s) in lines.enumerated() {
                centered(s,lines.count>1 ? -28+CGFloat(i)*15:-21,i==0 ? 80:94,nameFace,text)
            }
            if let note {
                let percent=note.percentage
                let face=number((percent.count>=5 ? 22:25)*scale,.bold)
                centered(percent,lines.count>1 ? 10:4,94,face,high)
                centered("\(note.done) / \(note.total)",lines.count>1 ? 31:27,72,number(11*scale,.medium),muted)
            } else {
                let message=twoLines(content.reading.message,face:font(11*scale),width:76*scale)
                for (i,s) in message.enumerated() {
                    centered(s,10+CGFloat(i)*15,78,font(11*scale),warning)
                }
            }
        }
    }

    private func satellite(_ r:CGRect,number index:Int,done:Bool,hot:Bool) {
        let d=r.width, center=CGPoint(x:r.midX,y:r.midY)
        if hot {
            let border=NSBezierPath(ovalIn:r.insetBy(dx:-min(2,d*0.07),dy:-min(2,d*0.07)))
            text.setStroke();border.lineWidth=min(1.4,d*0.065);border.stroke()
        }
        let disc=NSBezierPath(ovalIn:r)
        (done ? high:(hot ? soft:surface)).setFill();disc.fill()
        if !done {
            let weight=min(1.6,d*0.095)
            let edge=NSBezierPath(ovalIn:r.insetBy(dx:weight/2,dy:weight/2))
            edge.lineWidth=weight
            (hot ? high:empty).setStroke();edge.stroke()
        }
        let title=String(index+1)
        let n=min(15,d*(title.count>2 ? 0.32:0.42))
        let face=self.number(n,.semibold)
        if d>=15 && PanelText.measure(title,face)<=d-3 {
            var labelRect=r
            if done && d>=31 {
                labelRect.origin.y-=d*0.095
                let down=r.midY+d*0.225
                line(CGPoint(x:r.midX-d*0.09,y:down),CGPoint(x:r.midX-d*0.025,y:down+d*0.065),mark,width:1.65)
                line(CGPoint(x:r.midX-d*0.025,y:down+d*0.065),CGPoint(x:r.midX+d*0.104,y:down-d*0.065),mark,width:1.65)
            }
            label(title,labelRect,face,done ? mark:text,.center)
        } else if done && d>=7 {
            circle(r.insetBy(dx:d*0.05,dy:d*0.05),checked:true)
        } else if done {dot(center.x,center.y,d/2,high)}
    }

    func orbit(_ layout:OrbitLayout,content:OrbitContent,highlight:Int?=nil) {
        for (i,r) in layout.steps.enumerated() where content.tasks.indices.contains(i) {
            satellite(layout.local(r),number:i,done:content.tasks[i].done,hot:i==highlight)
        }
        hub(layout.localHub,content:content,highlight:highlight)
    }
}
