import AppKit

// Instantiates our own views off screen. Never orders a window on screen,
// inspects a user's windows, posts synthetic input, or starts the app run loop.
@main @MainActor struct WindowTests {
    static func main() throws {
        let args=CommandLine.arguments
        let note=try JSONDecoder().decode(ProgressNote.self,from:Data(contentsOf:URL(fileURLWithPath:args[1])))
        precondition(note.valid)
        _=NSApplication.shared.setActivationPolicy(.prohibited)
        let image=WindowOwner.statusImage()
        precondition(image?.isTemplate==true)
        let lock=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {try? FileManager.default.removeItem(at:lock)}
        let owner=WindowOwner(lease:Lease(at:lock.path)!)
        let status=NSMenu()
        owner.fillMenu(status,fromStatus:true)
        let entries=status.items.map(\.title)
        precondition(entries.first=="显示悬浮窗" && entries.contains("移回屏幕上方"))
        precondition(entries.contains("隐藏悬浮窗") && entries.last=="退出项目进度")
        precondition(status.items.first?.action != nil && status.items.last?.action != nil)
        print("PASS · template icon, menu Show/Reset, independent Hide and Quit actions")
        let first=LocalProject(id:"a",name:"同名",roots:["/project-a"])
        let second=LocalProject(id:"b",name:"同名",roots:["/project-b"])
        let catalog=Catalog(projects:[first,second],route:.project(first.id),owner:"test")
        let choices=SourceMenu()
        var request:String?="none"
        choices.select={id in request=id}
        for pin in [nil,second.id] as [String?] {
            let menu=NSMenu()
            menu.autoenablesItems=false
            choices.append(to:menu,selection:Selection.resolve(catalog,pinned:pin),catalog:catalog,pinnedID:pin)
            precondition(menu.items[1].state==(pin==nil ? .on:.off))
            let projects=menu.items[2].submenu!.items
            precondition(projects.count==2 && projects[0].title != projects[1].title)
            precondition(projects[1].state==(pin==second.id ? .on:.off))
            choices.use(projects[1]);precondition(request==second.id)
            choices.use(menu.items[1]);precondition(request==nil)
        }
        print("PASS · native menu follows by default, disambiguates labels and checks the selected ID")
        let bar=StripView(frame:CGRect(origin:.zero,size:StripSize.regular.size))
        let panel=FloatingPanel(title:"Offscreen strip",view:bar)
        let list=Checklist(frame:NSRect(x:0,y:0,width:468,height:496))
        let detail=FloatingPanel(title:"Offscreen detail",view:list)
        for window in [panel,detail] {
            precondition(window.styleMask.contains(.nonactivatingPanel))
            precondition(!window.styleMask.contains(.resizable) && !window.isMovableByWindowBackground)
            precondition(window.level == .floating && !window.canBecomeKey && !window.canBecomeMain)
            precondition(!window.isVisible && !window.hidesOnDeactivate)
        }
        let samples=StripSize.allCases.map(\.dimensions)+[
            StripDimensions(length:280,height:56,diameter:48)!,
            StripDimensions(length:610,height:100,diameter:24)!,
            StripDimensions(length:424,height:32,diameter:10)!
        ]
        let area=CGRect(x:0,y:0,width:1440,height:850)
        for size in samples {
            bar.diameter=CGFloat(size.diameter)
            bar.update(.ready(note),showGoal:false,lock:false)
            let fitted=bar.fittedSize(size,in:area)
            panel.placeStrip(CGRect(origin:CGPoint(x:120,y:220),size:fitted))
            precondition(panel.minSize==fitted && panel.maxSize==fitted)
            panel.setFrameOrigin(CGPoint(x:140,y:245))
            precondition(panel.frame.size==fitted)
            bar.layoutSubtreeIfNeeded()
            precondition(bar.handle.draggingEnabled && !bar.toggle.frame.isEmpty)
            precondition(bar.bounds.width==fitted.width && !bar.toggle.frame.intersects(bar.more.frame))
            let grid=bar.geometry(bar.bounds.size).grid
            precondition(grid.count==(note.total>20 ? note.groups.count:note.total))
            precondition(grid.diameter==CGFloat(size.diameter) && grid.rows==1)
            precondition(grid.cells().count==note.circleCount)
            for (index,cell) in grid.cells() {
                bar.point(at:CGPoint(x:cell.midX,y:cell.midY))
                precondition(bar.pointed==index && bar.toggle.frame.contains(cell))
            }
            bar.update(.ready(note),showGoal:true,lock:true)
            precondition(!bar.handle.draggingEnabled && bar.fittedSize(size,in:area)==size.size)
            precondition(bar.toggle.accessibilityLabel()?.contains(note.goal)==true)
            precondition(bar.pointed==nil && bar.geometry(bar.bounds.size).grid.count==0)
            bar.update(.problem("便签不可用"),showGoal:false,lock:false)
            precondition(bar.toggle.accessibilityLabel()?.contains("不可用")==true)
            precondition(bar.geometry(bar.bounds.size).grid.count==0)
        }
        let long=ProgressNote(total:401,done:201,stamp:"",state:"进行中",goal:"检查",task:"",next:"",blocker:"",
             groups:(0..<401).map {Stage(name:"同名阶段",items:[Entry(id:"",label:"同名",done:$0%2==0)])})
        precondition(long.valid)
        bar.diameter=14
        bar.update(.ready(long),showGoal:false,lock:false)
        let fit=bar.fittedSize(StripSize.compact.dimensions,in:area)
        panel.placeStrip(CGRect(origin:.zero,size:fit))
        bar.layoutSubtreeIfNeeded()
        let all=bar.geometry(bar.bounds.size).grid
        precondition(all.cells().count==401 && all.rows==1 && fit.width>area.width && fit==panel.frame.size && fit.height==36 && bar.subviews.count==3)
        for (index,rect) in all.cells() {
            bar.point(at:CGPoint(x:rect.midX,y:rect.midY))
            precondition(bar.pointed==index && bar.toggle.frame.contains(rect) && rect.width==14 && rect.midY==18)
        }
        bar.update(.ready(long),showGoal:true,lock:false)
        precondition(bar.fittedSize(StripSize.compact.dimensions,in:area)==StripSize.compact.size)
        bar.update(.ready(long),showGoal:false,lock:false)
        precondition(bar.fittedSize(StripSize.compact.dimensions,in:area)==fit)
        bar.update(.loading,showGoal:false,lock:false,project:"其他项目")
        bar.layoutSubtreeIfNeeded()
        precondition(bar.pointed==nil && bar.geometry(bar.bounds.size).grid.count==0)
        print("PASS · 401 stages in one unbroken row wider than screen, no page buttons, independent hits, goal toggle, project and error reset")
        let domain="within.orbit.test."+UUID().uuidString
        let prefs=UserDefaults(suiteName:domain)!
        defer {prefs.removePersistentDomain(forName:domain)}
        let orbit=OrbitWindow(defaults:prefs)
        let orbitView=orbit.view
        orbit.canExpand={true}
        orbit.update(OrbitContent(project:"离屏测试",reading:.ready(note)),locked:false)
        orbit.layout(center:CGPoint(x:area.maxX+10,y:area.maxY+10),area:area,expanded:false)
        let rest=orbitView.geometry!
        precondition(!orbit.panel.isVisible && !orbit.panel.styleMask.contains(.resizable))
        precondition(orbit.panel.frame==rest.frame && rest.steps.isEmpty)
        func wait(_ time:TimeInterval) {RunLoop.main.run(until:Date().addingTimeInterval(time))}
        orbitView.point(CGPoint(x:rest.localHub.midX,y:rest.localHub.midY))
        wait(0.19)
        let open=orbitView.geometry!
        precondition(orbit.expanded && open.steps.count==note.total)
        precondition(open.hub==rest.hub && open.frame==orbit.panel.frame && area.contains(open.frame))
        var selected:Int?
        orbitView.activate={index in selected=index}
        for i in [0,note.total/2,note.total-1] {
            let tile=open.local(open.steps[i])
            orbitView.point(CGPoint(x:tile.midX,y:tile.midY))
            precondition(orbitView.highlighted==i && orbitView.accessibilityPerformPress() && selected==i)
            precondition(orbitView.accessibilityLabel()?.contains("第 \(i+1) 项")==true)
        }
        orbitView.point(nil)
        orbitView.point(CGPoint(x:open.localHub.midX,y:open.localHub.midY))
        wait(0.3)
        precondition(orbit.expanded && orbitView.highlighted==nil)
        orbit.remember()
        let anchor=prefs.dictionary(forKey:"orbitAnchor")!
        precondition(anchor["x"] as? Double == rest.hub.midX/area.width)
        orbitView.point(nil)
        wait(0.33)
        precondition(!orbit.expanded && orbit.panel.frame==rest.frame)
        orbitView.point(CGPoint(x:rest.localHub.midX,y:rest.localHub.midY))
        orbit.fold()
        wait(0.18)
        precondition(!orbit.expanded && !orbit.panel.isVisible)
        print("PASS · actual orbit view, delayed hover, crossing gaps, mouse exit, corner clamp, anchor persistence, task selection and cancelled reveal")
        // AppKit event values are delivered only to this off-screen NSView.
        // The test never posts them to the system or touches a real cursor.
        func event(_ type:NSEvent.EventType,at screenPoint:CGPoint)->NSEvent {
            NSEvent.mouseEvent(with:type,location:orbit.panel.convertPoint(fromScreen:screenPoint),
                                modifierFlags:[],timestamp:0,windowNumber:orbit.panel.windowNumber,
                                context:nil,eventNumber:1,clickCount:1,pressure:1)!
        }
        var moves=0
        orbitView.drag={ point,finish in
            orbit.layout(center:point,area:area,expanded:false)
            moves+=1
            if finish {orbit.remember()}
        }
        for point in [CGPoint(x:-60,y:-70),CGPoint(x:1,y:900),CGPoint(x:1600,y:-6),CGPoint(x:600,y:400)] {
            let hub=orbitView.geometry!.hub
            orbitView.mouseDown(with:event(.leftMouseDown,at:CGPoint(x:hub.midX,y:hub.midY)))
            orbitView.mouseDragged(with:event(.leftMouseDragged,at:point))
            orbitView.mouseUp(with:event(.leftMouseUp,at:point))
            orbit.fold()
            precondition(orbitView.geometry!.hub==OrbitLayout.hub(at:point,diameter:124,in:area))
            precondition(area.contains(orbit.panel.frame))
        }
        precondition(moves==8 && !orbit.panel.isVisible)
        orbitView.locked=true
        orbitView.mouseDown(with:event(.leftMouseDown,at:CGPoint(x:600,y:400)))
        orbitView.mouseDragged(with:event(.leftMouseDragged,at:.zero))
        orbitView.mouseUp(with:event(.leftMouseUp,at:.zero))
        precondition(moves==8)
        print("PASS · dragging from the hub, corners and movement lock, no resize")
        list.display(note,locked:false)
        list.layoutSubtreeIfNeeded()
        guard let scroll=list.subviews.compactMap({$0 as? NSScrollView}).first,
              let doc=scroll.documentView else { fatalError("scroll missing") }
        precondition(doc.subviews.count==note.total+note.groups.count)
        precondition(doc.isFlipped && doc.frame.width > 390 && scroll.hasVerticalScroller)
        let rows=doc.subviews.filter{$0.accessibilityRole() == (note.grouped ? .staticText:.button)}
        precondition(rows.count==note.circleCount)
        for i in [rows.count-1,0,rows.count/2,0] {
            list.focus(i)
            precondition(list.targetedIndex==i && doc.visibleRect.intersects(rows[i].frame))
        }
        list.focus(nil)
        precondition(list.targetedIndex==nil)
        list.display(note,locked:true,individual:true)
        let actual=doc.subviews.filter{$0.accessibilityRole() == .button}
        for i in [note.total-1,note.total/2,0] {
            list.focus(i)
            precondition(list.targetedIndex==i && doc.visibleRect.intersects(actual[i].frame))
        }
        list.focus(nil)
        let row=doc.subviews[1]
        let old=row.frame.height
        let content=doc.subviews.reduce(CGFloat(0)) { $0+$1.frame.height }
        precondition(row.accessibilityPerformPress())
        precondition(row.frame.height>old && doc.frame.height==max(content+row.frame.height-old,scroll.contentSize.height))
        precondition(row.accessibilityPerformPress() && row.frame.height==old)
        if let last=doc.subviews.last {
            doc.scrollToVisible(last.frame)
            precondition(doc.visibleRect.intersects(last.frame))
        }
        precondition(!panel.isVisible && !detail.isVisible)
        list.clearProject()
        precondition(doc.subviews.isEmpty)
        print("PASS · off-screen AppKit panels, non-key, 6 automatic sizes, accessibility, disclosure, \(note.total) items and \(note.groups.count) groups, last visible")
    }
}
