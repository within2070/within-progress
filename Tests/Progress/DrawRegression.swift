import AppKit

// Regression for the main-thread abort in ItemView.draw -> Paint.entry.
// Exercise every item, not only the small visible portion of a preview.
// A private bitmap is the render target. No screen access or input events.
@main @MainActor struct DrawRegression {
    static func main() throws {
        _=NSApplication.shared.setActivationPolicy(.prohibited)
        let notes=try CommandLine.arguments.dropFirst().map {
            try JSONDecoder().decode(ProgressNote.self,from:Data(contentsOf:URL(fileURLWithPath:$0)))
        }
        precondition(!notes.isEmpty && notes.allSatisfy(\.valid))
        let list=Checklist(frame:NSRect(x:0,y:0,width:468,height:496))
        let rep=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:1200,pixelsHigh:820,
            bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        let bitmap=NSGraphicsContext(bitmapImageRep:rep)!
        let ctx=bitmap.cgContext
        ctx.translateBy(x:0,y:820)
        ctx.scaleBy(x:2,y:-2)
        NSGraphicsContext.current=NSGraphicsContext(cgContext:ctx,flipped:true)
        let cases=[Entry(id:"",label:"仅文字条目。换行与编号均可缺省。",done:false),
                   Entry(id:"A02.2",label:"Plugin 8 / 操作表 · 路由 🎙️。测试 𝄞 蓝色与 🧑‍💻。",done:true),
                   Entry(id:"123456789.8",label:String(repeating:"多字节与标点 ABC ①。",count:24),done:true),
                   Entry(id:"01.2",label:"测试 与 e\u{301} 多种语言 문자 عربي",done:false)]
        var drawn=0,opened=0,verified=0,stages=0
        for dark in [false,true] {
            list.appearance=NSAppearance(named:dark ? .darkAqua:.aqua)
            let ink=Paint(dark:dark)
            for kind in StripSize.allCases {
                let width=max(446,kind.size.width)
                list.setFrameSize(NSSize(width:width,height:496))
                for note in notes {
                    autoreleasepool {
                        let name=kind == .compact ? "特别长的项目名称":"项目进度"
                        let size=ink.fittedSize(kind.dimensions,available:CGSize(width:590,height:720),
                                               project:name,pinned:dark,note:note)
                        let grid=ink.layout(size,project:name,pinned:dark,note:note,diameter:CGFloat(kind.dimensions.diameter)).grid
                        let expected=note.total>20 ? note.groups.map{$0.items.map(\.done)}:note.groups.flatMap{$0.items.map{[$0.done]}}
                        var painted=0
                        func green(_ x:CGFloat,_ y:CGFloat)->Bool {
                            let color=rep.colorAt(x:Int(x*2),y:Int(y*2))!.usingColorSpace(.sRGB)!
                            return color.greenComponent-color.redComponent>0.2
                        }
                        ink.strip(size,reading:.ready(note),goal:false,locked:false,project:name,pinned:dark,diameter:CGFloat(kind.dimensions.diameter))
                        for (index,cell) in grid.cells() {
                            precondition(index==painted)
                            let flags=expected[index], done=flags.filter{$0}.count
                            if note.total>20 {stages+=1}
                            if note.total>20 && done<flags.count {
                                let fraction=CGFloat(done)/CGFloat(flags.count)
                                let radius=cell.width/2-min(2.6,max(1.55,cell.width*0.096))/2-0.3
                                // Sample clockwise from twelve o'clock away from rounded caps.
                                for i in 1..<16 {
                                    let part=CGFloat(i)/16
                                    if abs(part-fraction)<0.065 {continue}
                                    let angle=2*CGFloat.pi*part
                                    let on=green(cell.midX+radius*sin(angle),cell.midY-radius*cos(angle))
                                    precondition(on==(part<fraction),"arc \(index) sample \(i) of 16")
                                }
                            } else {
                                precondition(green(cell.midX,cell.minY+cell.height*0.29)==(done==flags.count))
                            }
                            painted+=1
                        }
                        precondition(painted==expected.count)
                        verified+=painted
                        list.display(note,locked:false,project:"进度 · Project",pinned:dark)
                        list.layoutSubtreeIfNeeded()
                        list.draw(list.bounds)
                        let scroll=list.subviews.compactMap{$0 as? NSScrollView}.first!
                        let rows=scroll.documentView!.subviews
                        precondition(rows.count==note.total+note.groups.count)
                        for row in rows {
                            autoreleasepool {
                                row.draw(row.bounds)
                                if row.accessibilityRole() == .button {
                                    drawn+=1
                                    precondition(row.accessibilityPerformPress())
                                    row.draw(row.bounds)
                                    opened+=1
                                    precondition(row.accessibilityPerformPress())
                                    row.draw(row.bounds)
                                }
                            }
                        }
                        list.clearProject()
                    }
                }
                for item in cases {
                    let h=ink.height(item,width:width)
                    precondition(h.isFinite && h>35)
                    ink.entry(item,in:CGRect(x:0,y:0,width:width,height:h),open:true,hot:true)
                }
            }
        }
        let n=notes.reduce(0){$0+$1.total}
        precondition(drawn==n*6 && opened==drawn)
        precondition(verified==notes.reduce(0){$0+($1.total>20 ? $1.groups.count:$1.total)}*6)
        NSGraphicsContext.current=nil
        print("PASS · \(verified-stages) rendered item states and \(stages) stage rings against checklist order and independent fractions")
        print("PASS · release row drawing, \(notes.count) notes, \(n) items, 2 themes × 3 widths, \(opened) expansions, \(drawn*3) row draws, long/blank/Unicode labels")
    }
}
