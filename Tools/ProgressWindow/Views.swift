import AppKit

@MainActor
class Surface: NSView {
    var hover: ((Bool) -> Void)?
    var showMenu: ((NSEvent) -> Void)?
    private var area: NSTrackingArea?
    override var isFlipped:Bool { true }
    override var acceptsFirstResponder: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area { removeTrackingArea(area) }
        let a=NSTrackingArea(rect:.zero,options:[.inVisibleRect,.activeAlways,.mouseEnteredAndExited],
                             owner:self,userInfo:nil)
        addTrackingArea(a)
        area=a
    }
    override func mouseEntered(with event:NSEvent) { hover?(true) }
    override func mouseExited(with event:NSEvent) { hover?(false) }
    override func rightMouseDown(with event:NSEvent) { showMenu?(event) }
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay=true
    }
}

// Transparent, accessible hit regions. Their labels and symbols are painted in the owner.
@MainActor
final class HitRegion: NSView {
    var press: (()->Void)?
    var contextual: ((NSEvent)->Void)?
    var beginDrag: ((NSEvent)->Void)?
    var hover: ((Bool)->Void)?
    var moved: ((NSEvent?)->Void)?
    var draggingEnabled=false
    private var area: NSTrackingArea?
    init(label:String) {
        super.init(frame:.zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(label)
    }
    required init?(coder:NSCoder) { nil }
    override func acceptsFirstMouse(for event:NSEvent?) -> Bool { true }
    override func resetCursorRects() {
        addCursorRect(bounds,cursor:draggingEnabled ? .openHand:.pointingHand)
    }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area { removeTrackingArea(area) }
        guard hover != nil || moved != nil else { return }
        var options:NSTrackingArea.Options=[.inVisibleRect,.activeAlways,.mouseEnteredAndExited]
        if moved != nil { options.insert(.mouseMoved) }
        let a=NSTrackingArea(rect:.zero,options:options,owner:self,userInfo:nil)
        addTrackingArea(a);area=a
    }
    override func mouseEntered(with event:NSEvent) { hover?(true);moved?(event) }
    override func mouseMoved(with event:NSEvent) { moved?(event) }
    override func mouseExited(with event:NSEvent) { hover?(false);moved?(nil) }
    override func mouseDown(with event:NSEvent) {
        if event.modifierFlags.contains(.control) { contextual?(event) }
        else if draggingEnabled || (event.modifierFlags.contains(.option) && beginDrag != nil) {beginDrag?(event)}
        else { press?() }
    }
    override func rightMouseDown(with event:NSEvent) { contextual?(event) }
    override func accessibilityPerformPress()->Bool {
        guard let press else { return false }
        press()
        return true
    }
}

@MainActor
final class StripView: Surface {
    let handle=HitRegion(label:"移动悬浮条")
    let toggle=HitRegion(label:"切换项目进度和小目标")
    let more=HitRegion(label:"悬浮条菜单")
    var diameter=CGFloat(StripDimensions.standard.diameter) {
        didSet {
            if diameter != oldValue {resetGrid()}
        }
    }
    func resetGrid() {
        point(at:nil)
        needsLayout=true
        needsDisplay=true
    }
    private(set) var pointed:Int?
    var pointChanged: ((Int?)->Void)?
    private var menuHot=false
    private var locked=false
    private var goal=false
    private var project="跟随对话"
    private var pinned=false
    private var reading: Reading = .loading
    override init(frame:NSRect) {
        super.init(frame:frame)
        for v in [handle,toggle,more] {
            addSubview(v)
            v.contextual={ [weak self] e in self?.showMenu?(e) }
        }
        toggle.moved={ [weak self] event in
            guard let self else {return}
            self.point(at:event.map { self.convert($0.locationInWindow,from:nil) })
        }
        more.hover={ [weak self] b in
            self?.menuHot=b
            self?.needsDisplay=true
        }
        more.toolTip="悬浮条设置、项目和显示选项"
        toggle.setAccessibilityHelp("20 项内一圈一项，超过后每圈显示一个阶段的完成率。点击切换小目标，按住 Option 拖动可平移。")
    }
    required init?(coder:NSCoder) { nil }
    func geometry(_ size:CGSize) -> StripLayout {
        Paint(self).layout(size,project:project,pinned:pinned,note:goal ? nil:reading.note,diameter:diameter)
    }
    func fittedSize(_ dimensions:StripDimensions,in area:CGRect)->CGSize {
        Paint(self).fittedSize(dimensions,available:area.size,project:project,pinned:pinned,
                               note:goal ? nil:reading.note)
    }
    func point(at location:CGPoint?) {
        let index=location.flatMap { geometry(bounds.size).grid.item(at:$0) }
        guard index != pointed else {return}
        pointed=index
        pointChanged?(index)
        needsDisplay=true
    }
    override func layout() {
        super.layout()
        let l=geometry(bounds.size)
        handle.frame=l.grip
        more.frame=l.menu
        toggle.frame=l.label.union(l.body)
    }
    func update(_ data:Reading, showGoal:Bool, lock:Bool, project name:String="项目进度",pinned fixed:Bool=false) {
        if reading != data || project != name || pinned != fixed || goal != showGoal {point(at:nil)}
        reading=data;goal=showGoal;locked=lock
        project=name;pinned=fixed
        let source=(fixed ? "固定到":"跟随对话，")+name+"，"
        handle.draggingEnabled = !locked
        handle.setAccessibilityLabel(locked ? "解锁位置":"拖动悬浮条")
        handle.toolTip = locked ? "位置已锁定，点按解锁":"按住这里拖动"
        window?.invalidateCursorRects(for:handle)
        if let note=data.note {
            let scope=note.grouped ? "按 \(note.circleCount) 个阶段显示，":"逐项显示，"
            let progress=scope+"已验 \(note.done) 项，共 \(note.total) 项，\(note.percentage)"
            toggle.setAccessibilityLabel(source+(goal ? "\(note.state)，\(note.goal)。点按显示进度":progress+"。点按显示小目标"))
            toggle.toolTip=nil
        } else {
            toggle.setAccessibilityLabel(source+data.message+"。点按重试")
            toggle.toolTip="\(name) · \(data.message) · 点按刷新，右键选择项目"
        }
        needsLayout=true;needsDisplay=true
    }
    override func draw(_ dirtyRect:NSRect) {
        Paint(self).strip(bounds.size,reading:reading,goal:goal,locked:locked,hoveringMenu:menuHot,
                          project:project,pinned:pinned,focus:pointed,diameter:diameter)
    }
}

private final class FlippedDocument: NSView {
    override var isFlipped:Bool { true }
}

@MainActor
private final class StageView: NSView {
    let stage:Stage
    var targeted=false {didSet {needsDisplay=true}}
    override var isFlipped:Bool { true }
    init(_ stage:Stage) {
        self.stage=stage
        super.init(frame:.zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        setAccessibilityLabel("\(stage.name)，已验 \(stage.count) 项，共 \(stage.items.count) 项，\(stage.progress.percentage)")
    }
    required init?(coder:NSCoder) { nil }
    override func draw(_ dirtyRect:NSRect) { Paint(self).heading(stage,bounds,targeted:targeted) }
}

@MainActor
private final class ItemView: Surface {
    let entry:Entry
    let key:String
    private var hot=false
    var targeted=false {didSet {needsDisplay=true}}
    var expanded=false {
        didSet {
            needsDisplay=true
            setAccessibilityLabel((entry.done ? "已验，":"待验，")+entry.id+" "+(expanded ? entry.label:entry.title))
            setAccessibilityHelp(expanded ? "收起详情":"展开验收详情")
        }
    }
    var press: (()->Void)?
    init(_ entry:Entry,key:String) {
        self.entry=entry;self.key=key
        super.init(frame:.zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        hover={ [weak self] b in self?.hot=b;self?.needsDisplay=true }
    }
    required init?(coder:NSCoder) { nil }
    override func mouseDown(with event:NSEvent) {
        if event.modifierFlags.contains(.control){showMenu?(event)} else {press?()}
    }
    override func accessibilityPerformPress()->Bool { press?();return true }
    override func resetCursorRects() { addCursorRect(bounds,cursor:.pointingHand) }
    override func draw(_ dirtyRect:NSRect) { Paint(self).entry(entry,in:bounds,open:expanded,hot:hot,targeted:targeted) }
}

@MainActor
final class Checklist: Surface {
    let close=HitRegion(label:"收起清单")
    private let scroll=NSScrollView()
    private let doc=FlippedDocument()
    private var note:ProgressNote?
    private var individual=false
    private var project="跟随对话"
    private var pinned=false
    private var locked=false
    private var openKeys=Set<String>()
    private var cells=[NSView]()
    private var rows=[ItemView]()
    private var stages=[StageView]()
    private(set) var targetedIndex:Int?
    private var lastSize=CGSize.zero
    override init(frame:NSRect) {
        super.init(frame:frame)
        scroll.hasVerticalScroller=true
        scroll.hasHorizontalScroller=false
        scroll.scrollerStyle = .overlay
        scroll.autohidesScrollers=true
        scroll.borderType = .noBorder
        scroll.drawsBackground=false
        scroll.documentView=doc
        scroll.contentView.drawsBackground=false
        scroll.verticalScrollElasticity = .automatic
        scroll.setAccessibilityLabel("按阶段排列的验收清单")
        addSubview(scroll);addSubview(close)
        close.toolTip="收起清单"
        close.contextual={ [weak self] e in self?.showMenu?(e) }
    }
    required init?(coder:NSCoder) { nil }
    override func mouseDown(with event:NSEvent) {
        if event.modifierFlags.contains(.control) {showMenu?(event)}
    }
    override func draw(_ dirtyRect:NSRect) {
        if let note { Paint(self).details(bounds,note:note,locked:locked,project:project,pinned:pinned) }
    }
    override func layout() {
        super.layout()
        guard bounds.size != lastSize, bounds.width>0 else { return }
        lastSize=bounds.size
        close.frame=CGRect(x:bounds.width-41,y:5,width:34,height:32)
        scroll.frame=CGRect(x:1,y:Paint.headerHeight,width:bounds.width-2,
                            height:max(1,bounds.height-Paint.headerHeight-Paint.footerHeight))
        positionRows()
    }
    func clearProject() {
        focus(nil)
        rows.removeAll()
        stages.removeAll()
        note=nil;project="";pinned=false
        for cell in cells { cell.removeFromSuperview() }
        cells.removeAll();openKeys.removeAll()
        scroll.contentView.scroll(to:.zero)
        setAccessibilityLabel("项目验收清单")
        needsDisplay=true
    }
    func focus(_ index:Int?) {
        if let old=targetedIndex {
            if stages.indices.contains(old) {stages[old].targeted=false}
            if rows.indices.contains(old) {rows[old].targeted=false}
        }
        targetedIndex=nil
        if note?.grouped==true && !individual {
            guard let index,stages.indices.contains(index) else {return}
            let header=stages[index]
            header.targeted=true
            targetedIndex=index
            let y=min(header.frame.minY,max(0,doc.bounds.height-scroll.contentSize.height))
            scroll.contentView.scroll(to:CGPoint(x:0,y:y))
            scroll.reflectScrolledClipView(scroll.contentView)
            return
        }
        guard let index,rows.indices.contains(index) else {return}
        let row=rows[index]
        targetedIndex=index
        row.targeted=true
        var target=row.frame
        target.size.height=min(target.height,scroll.contentSize.height)
        doc.scrollToVisible(target)
    }
    func display(_ fresh: ProgressNote, locked:Bool,project name:String="项目进度",pinned fixed:Bool=false,
                 individual:Bool=false) {
        self.individual=individual
        self.locked=locked;project=name;pinned=fixed
        setAccessibilityLabel("\(name)，\(fresh.state)，\(fresh.goal)")
        needsDisplay=true
        guard fresh != note else { return }
        note=fresh
        focus(nil)
        rows.removeAll(keepingCapacity:true)
        stages.removeAll(keepingCapacity:true)
        for cell in cells { cell.removeFromSuperview() }
        cells.removeAll(keepingCapacity:true)
        var keys=Set<String>()
        for group in fresh.groups {
            let header=StageView(group)
            stages.append(header)
            cells.append(header)
            for entry in group.items {
                let key=group.name+"|"+(entry.id.isEmpty ? entry.label:entry.id)
                keys.insert(key)
                let cell=ItemView(entry,key:key)
                cell.expanded=openKeys.contains(key)
                cell.showMenu={ [weak self] e in self?.showMenu?(e) }
                cell.press={ [weak self, weak cell] in
                    guard let self, let cell else { return }
                    cell.expanded.toggle()
                    if cell.expanded { self.openKeys.insert(cell.key) }
                    else { self.openKeys.remove(cell.key) }
                    self.positionRows()
                    if cell.expanded {
                        var target=cell.frame
                        target.size.height=min(target.height, self.scroll.contentSize.height)
                        self.doc.scrollToVisible(target)
                    }
                }
                cells.append(cell)
                rows.append(cell)
            }
        }
        openKeys.formIntersection(keys)
        for cell in cells { doc.addSubview(cell) }
        positionRows()
    }
    private func positionRows() {
        let width=scroll.contentSize.width
        guard width>0 else { return }
        let original=scroll.contentView.bounds.origin.y
        let ink=Paint(self)
        var y:CGFloat=0
        for cell in cells {
            let height:CGFloat
            if let row=cell as? ItemView {
                height=row.expanded ? ink.height(row.entry,width:width):35
            } else { height=31 }
            cell.frame=CGRect(x:0,y:y,width:width,height:height)
            y+=height
        }
        doc.setFrameSize(CGSize(width:width,height:max(y,scroll.contentSize.height)))
        scroll.contentView.scroll(to:NSPoint(x:0,y:min(max(0,original),max(0,y-scroll.contentSize.height))))
        scroll.reflectScrolledClipView(scroll.contentView)
    }
}
