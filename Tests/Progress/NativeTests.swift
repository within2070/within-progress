import Foundation
import CoreGraphics
import Darwin

// Only synthetic notes in a disposable directory. No AppKit activation or input injection.
final class Results: @unchecked Sendable {
    private let lock=NSLock()
    private let changed=DispatchSemaphore(value:0)
    private var results=[Reading]()
    func add(_ data:Reading) {
        lock.lock();results.append(data);lock.unlock()
        changed.signal()
    }
    func next(_ expected:Int?,_ n:Int=0) {
        precondition(changed.wait(timeout:.now()+6) == .success,"note did not refresh")
        lock.lock();let data=results.removeFirst();lock.unlock()
        if let expected {
            precondition(data.note?.done==expected && data.note?.total==n, "wrong result \(data)")
        } else {
            switch data {
            case .missing, .problem: break
            default: fatalError("stale data \(data)")
            }
        }
    }
    func unchanged() {
        precondition(changed.wait(timeout:.now() + .milliseconds(340)) == .timedOut,"unexpected change")
    }
}

func fixture(_ done:Int,_ total:Int,state:String="待确认") -> Data {
    Data(("# Within 测试\n| 当前任务 | \(state) · 核验新便签。仅临时目录。 |\n## 阶段\n" +
          String(repeating:"- [x] A01 已验\n", count:done)+String(repeating:"- [ ] A02 待验\n",count:total-done)).utf8)
}

func events(_ script:URL) throws {
    let fm=FileManager.default
    let base=fm.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
    try fm.createDirectory(at:base,withIntermediateDirectories:true)
    defer {try? fm.removeItem(at:base)}
    let root=base.appendingPathComponent("带空格的 Within 临时项目",isDirectory:true)
    try fm.createDirectory(at:root,withIntermediateDirectories:true)
    let reader=Reader(root:root,script:script)
    let f=reader.url
    let results=Results()
    let monitor=NoteMonitor(reader) { results.add($0) }
    monitor.start()
    results.next(nil)
    try fixture(1,3).write(to:f)
    results.next(1,3)
    try fixture(2,3).write(to:f)
    results.next(2,3)
    try fixture(3,4).write(to:f,options:.atomic)
    results.next(3,4)
    try fixture(4,5).write(to:f)
    results.next(4,5)
    try fixture(1,2).write(to:root.appendingPathComponent("unrelated"))
    results.unchanged()
    try fm.removeItem(at:f)
    results.next(nil)
    try fixture(60,120).write(to:f,options:.atomic)
    results.next(60,120)
    try Data([255,251]).write(to:f)
    results.next(nil)
    try fixture(3,7).write(to:f)
    results.next(3,7)
    let other=base.appendingPathComponent("other.md")
    try fixture(9,9).write(to:other)
    try fm.removeItem(at:f)
    try fm.createSymbolicLink(at:f,withDestinationURL:other)
    results.next(nil)
    try fixture(8,12).write(to:f,options:.atomic)
    results.next(8,12)
    precondition(tryFile(other)==fixture(9,9))
    for i in 1...14 { try fixture(i,20).write(to:f,options:.atomic) }
    results.next(14,20)
    try fixture(14,20,state:"已暂停").write(to:f,options:.atomic)
    results.next(14,20)
    precondition(reader.load().note?.state=="已暂停")
    try Data(repeating:65,count:2*1024*1024+1).write(to:f)
    results.next(nil)
    try fixture(20,20).write(to:f)
    results.next(20,20)
    monitor.refresh()
    results.next(20,20)
    monitor.stop()
    try fixture(2,10).write(to:f)
    results.unchanged()
    print("PASS · live event series, atomic rebinding, missing/recreated, corrupt, link, oversized, rapid saves, state-only, manual refresh, stop")
}
func tryFile(_ url:URL) -> Data? { try? Data(contentsOf:url) }

func layoutTests() {
    var combinations=0
    // Vary text-mode defaults independently of the measured row geometry.
    for width in [280,281,368,404,405,468,510,511,554,720,1920] {
        for h in [32,36,40,46,56,74,120] {
            for diameter in [10,14,15,16,20,23,24,28,32,40,48] {
                guard let value=StripDimensions(length:width,height:h,diameter:diameter) else {continue}
                for title:CGFloat in [46,75,900] {
                    for count in [0,1,2,6,10,14,19,20,21,39,40,41,100,401] {
                        for grouped in [true,false] where grouped || count<=20 {
                            let screen=value.size
                            func measure(_ size:CGSize)->StripLayout {
                                StripLayout(size,projectWidth:title,total:count,grouped:grouped,
                                            diameter:CGFloat(diameter))
                            }
                            let first=measure(screen)
                            let size=first.fittedSize
                            let layout=measure(size)
                            let grid=layout.grid
                            precondition(size.height==value.size.height)
                            if count==401 {precondition(size.width>screen.width)}
                            precondition(layout.numeric.maxX==layout.menu.minX && layout.menu.maxX==size.width)
                            precondition(grid.diameter==CGFloat(diameter))
                            precondition(grid.rows==(count>0 ? 1:0))
                            precondition(grid.count==count && grid.cells().count==count)
                            precondition(layout.fittedSize==size)
                            var index=0
                            var last:CGRect?
                            for (i,rect) in grid.cells() {
                                precondition(i==index)
                                index+=1
                                precondition(rect.width==grid.diameter && rect.height==grid.diameter)
                                precondition(rect.minX>layout.label.maxX && rect.maxX<layout.numeric.minX)
                                precondition(rect.minY>3.99 && rect.maxY<=size.height-3.99)
                                if i==0 {precondition(rect.minX-layout.label.maxX==7)}
                                if i==count-1 {precondition(layout.numeric.minX-rect.maxX==7)}
                                if let p=last {
                                    precondition(p.minY==rect.minY && p.maxX<rect.minX)
                                }
                                if count==20 || (count==401 && (i==0 || i==400)) {
                                    precondition(grid.item(at:CGPoint(x:rect.midX,y:rect.midY))==i)
                                }
                                last=rect
                            }
                            precondition(index==count && grid.item(at:.zero)==nil)
                            combinations+=1
                        }
                    }
                }
            }
        }
    }
    // Each extra circle adds only its diameter and spacing, regardless of text mode length.
    var previous:CGFloat=0
    for count in 1...20 {
        let l=StripLayout(CGSize(width:1400,height:40),projectWidth:127,total:count)
        let s=l.fittedSize
        precondition(l.grid.rows==1 && s.height==40)
        if count>1 {precondition(s.width-previous == ((count-1)%5==0 ? 22:19))}
        previous=s.width
    }
    for kind in StripSize.allCases {
        for frame in [CGRect(x:0,y:35,width:1440,height:808),CGRect(x:-1024,y:-360,width:1024,height:715),
                      CGRect(x:1800,y:110,width:900,height:510)] {
            let area=Placement.usable(frame)
            for y in [-1200.0,Double(area.midY),2600.0] {
                let proposed=CGRect(origin:CGPoint(x:area.maxX+500,y:y),size:kind.size)
                let b=Placement.clamp(proposed,into:area)
                let d=Placement.details(near:b,in:area)
                precondition(area.contains(b) && area.contains(d) && !d.intersects(b) && d.height>=200)
            }
            precondition(area.contains(Placement.initial(kind.size,in:area)))
            let large=CGSize(width:1920,height:120)
            let wide=Placement.initial(large,in:area)
            precondition(wide.size==large && wide.midX==area.midX)
            let left=Placement.strip(wide.offsetBy(dx:4000,dy:0),in:area)
            let right=Placement.strip(wide.offsetBy(dx:-4000,dy:0),in:area)
            precondition(left.minX==area.minX && right.maxX==area.maxX && left.size==right.size)
            precondition(area.contains(Placement.details(near:wide,in:area)))
        }
    }
    var v=Visibility()
    precondition(!v.show)
    v.clientRunning=true;precondition(!v.show)
    v.clientFrontmost=true;precondition(v.show)
    v.clientFrontmost=false;v.crossApp=true;precondition(v.show)
    v.clientRunning=false;precondition(!v.show)
    v.hide();precondition(!v.show && v.hiddenByUser)
    v.changedApplication();precondition(!v.show)
    v.restore();precondition(!v.show && !v.hiddenByUser)
    v.setScope(all:false);precondition(!v.show)
    v.restore();precondition(!v.show && !v.crossApp)
    v.changedApplication();precondition(!v.show)
    v.clientRunning=true;v.clientFrontmost=true;precondition(v.show)
    v.hide();v.changedApplication();precondition(!v.show)
    v.restore();precondition(v.show)
    for top in [true,false] {
        for front in [true,false] {
            v.clientRunning=false
            v.clientFrontmost=front
            v.setScope(all:top)
            precondition(!v.show)
            v.restore()
            precondition(!v.show)
            v.changedApplication()
            v.clientRunning=true
            precondition(v.show == (top || front))
        }
    }
    print("PASS · no host hides even raised/topmost, normal foreground scope, hide and restore")
    var h=RevealState()
    h.enter();precondition(h.mayOpen)
    h.reveal(locked:false);h.exit();precondition(h.mayClose)
    h.enter();precondition(!h.mayClose && h.visible)
    h.close();precondition(!h.mayOpen && !h.visible)
    h.exit();h.enter();precondition(h.mayOpen)
    h.reveal(locked:true);h.exit();precondition(!h.mayClose && h.visible)
    h.reset();precondition(!h.visible && !h.locked)
    func note(_ n:Int,_ d:Int)->ProgressNote {
        ProgressNote(total:d,done:n,stamp:"",state:"已暂停",goal:"确认",task:"",next:"",blocker:"",groups:[])
    }
    let book=note(44,120)
    precondition(book.percentage=="36.7%")
    func entries(_ marks:[Bool]) -> Stage {
        Stage(name:"重复",items:marks.map{Entry(id:"",label:"相同文字",done:$0)})
    }
    let sparse=ProgressNote(total:6,done:3,stamp:"",state:"待确认",goal:"确认",task:"",next:"",blocker:"",
                            groups:[entries([false,true,false]),entries([true,false,true])])
    precondition(sparse.valid && !sparse.grouped && sparse.circles.map(\.complete)==[false,true,false,true,false,true])
    for n in [19,20,21,120,3000] {
        let groups=[entries([true,true]),entries([false]),entries([true]+Array(repeating:false,count:n-4))]
        let mixed=ProgressNote(total:n,done:3,stamp:"",state:"待确认",goal:"核对",task:"",next:"",blocker:"",groups:groups)
        precondition(mixed.valid && mixed.grouped==(n>20) && mixed.circleCount==(n>20 ? 3:n))
        precondition(mixed.circles.count==mixed.circleCount)
        if n<=20 {
            precondition(mixed.circles.map(\.complete)==groups.flatMap{$0.items.map(\.done)})
        } else {
            precondition(mixed.circles==[Completion(done:2,total:2),Completion(done:0,total:1),Completion(done:1,total:n-3)])
            precondition(mixed.circles.map(\.complete)==[true,false,false])
            if n==21 {precondition(mixed.percentage=="14.3%" && mixed.circles[2].percentage=="5.6%")}
        }
    }
    precondition(Completion(done:999,total:1000).compact==">99%")
    precondition(!Completion(done:9999,total:10000).complete)
    precondition(Completion(done:1,total:1000).compact=="<1%")
    precondition(Completion(done:4,total:6).percentage=="66.7%")
    print("PASS · 19/20 individual, 21+ stages, uneven denominators, 0%, near 100% and complete")
    precondition(note(0,1).percentage=="0%" && note(1,1).percentage=="100%")
    precondition(note(1,3000).percentage=="<0.1%" && note(2999,3000).percentage=="<100%")
    print("PASS · \(combinations) content-sized layouts, unique cells, ordered sparse marks, no pagination, hit tests, 27 edge/display combinations")
}

@main struct NativeTests {
    static func main() throws {
        layoutTests()
        try events(URL(fileURLWithPath:CommandLine.arguments[1]))
    }
}
