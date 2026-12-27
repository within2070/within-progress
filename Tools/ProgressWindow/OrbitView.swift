import AppKit

@MainActor
final class OrbitView: NSView {
    var enter:((Bool)->Void)?
    var activate:((Int?)->Void)?
    var drag:((CGPoint,Bool)->Void)?
    var context:((NSEvent)->Void)?
    var locked=false
    private var area:NSTrackingArea?
    private var press:CGPoint?
    private(set) var dragging=false
    private var offset=CGPoint.zero
    private(set) var content=OrbitContent(project:"项目进度",reading:.loading)
    private(set) var geometry:OrbitLayout?
    private(set) var highlighted:Int?
    override var isFlipped:Bool {true}
    override func acceptsFirstMouse(for event:NSEvent?) -> Bool {true}

    override init(frame:NSRect) {
        super.init(frame:frame)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityHelp("悬停查看小目标，点击打开清单，拖到程序坞可停靠，拖回桌面恢复大小。右键打开设置。")
    }
    required init?(coder:NSCoder) {nil}

    func update(_ data:OrbitContent,locked:Bool) {
        content=data
        self.locked=locked
        if let index=highlighted,!data.tasks.indices.contains(index) {highlighted=nil}
        updateDescription()
        needsDisplay=true
    }
    func position(_ layout:OrbitLayout) {
        geometry=layout
        if layout.steps.isEmpty {highlighted=nil}
        updateDescription()
        window?.invalidateCursorRects(for:self)
        needsDisplay=true
    }
    private func updateDescription() {
        let summary=content.reading.note.map {"\($0.done) / \($0.total)，总进度 \($0.percentage)"} ?? content.reading.message
        let selected=highlighted.map { "，"+content.description($0) } ?? ""
        setAccessibilityLabel(content.project+"，"+summary+selected)
    }
    override func accessibilityPerformPress() -> Bool {activate?(highlighted);return true}
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area {removeTrackingArea(area)}
        let tracking=NSTrackingArea(rect:.zero,
            options:[.inVisibleRect,.activeAlways,.mouseEnteredAndExited,.mouseMoved,.enabledDuringMouseDrag],
            owner:self,userInfo:nil)
        addTrackingArea(tracking)
        area=tracking
    }
    override func resetCursorRects() {
        guard let geometry else {return}
        addCursorRect(geometry.localHub,cursor:locked ? .pointingHand:.openHand)
        for r in geometry.steps {addCursorRect(geometry.local(r),cursor:.pointingHand)}
    }
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay=true
    }
    override func draw(_ dirtyRect:NSRect) {
        NSGraphicsContext.current?.cgContext.clear(dirtyRect)
        guard let geometry else {return}
        Paint(self).orbit(geometry,content:content,highlight:highlighted)
    }

    func point(_ location:CGPoint?) {
        guard !dragging,let geometry else {return}
        let index=location.flatMap {geometry.step(at:$0)}
        if highlighted != index {
            highlighted=index
            updateDescription()
            needsDisplay=true
        }
        // Retain the satellites across the transparent gaps between the discs.
        let inside=location.map {geometry.steps.isEmpty ? geometry.containsHub($0):bounds.contains($0)} ?? false
        enter?(inside)
    }
    override func mouseMoved(with event:NSEvent) {point(convert(event.locationInWindow,from:nil))}
    override func mouseEntered(with event:NSEvent) {mouseMoved(with:event)}
    override func mouseExited(with event:NSEvent) {point(nil)}
    override func rightMouseDown(with event:NSEvent) {context?(event)}
    override func mouseDown(with event:NSEvent) {
        if event.modifierFlags.contains(.control) {context?(event);return}
        guard let geometry,let window else {return}
        let local=convert(event.locationInWindow,from:nil)
        if let i=geometry.step(at:local) {activate?(i);return}
        guard geometry.containsHub(local) else {return}
        let pointer=window.convertPoint(toScreen:event.locationInWindow)
        press=pointer
        offset=CGPoint(x:geometry.hub.midX-pointer.x,y:geometry.hub.midY-pointer.y)
    }
    override func mouseDragged(with event:NSEvent) {
        guard let press,let window,!locked else {return}
        let mouse=window.convertPoint(toScreen:event.locationInWindow)
        guard dragging || hypot(press.x-mouse.x,press.y-mouse.y)>3 else {return}
        dragging=true
        drag?(CGPoint(x:mouse.x+offset.x,y:mouse.y+offset.y),false)
    }
    override func mouseUp(with event:NSEvent) {
        guard press != nil,let window else {return}
        press=nil
        if dragging {
            let mouse=window.convertPoint(toScreen:event.locationInWindow)
            dragging=false
            drag?(CGPoint(x:mouse.x+offset.x,y:mouse.y+offset.y),true)
            point(convert(window.convertPoint(fromScreen:mouse),from:nil))
        } else {activate?(nil)}
    }
}

// Own the orbit's anchor separately from the strip. Its expanded bounds must
// never be mistaken for the location the user dragged the main circle to.
@MainActor
final class OrbitWindow {
    let view=OrbitView(frame:NSRect(x:0,y:0,width:130,height:130))
    lazy var panel=FloatingPanel(title:"项目进度",view:view)
    var canExpand:(()->Bool)?
    var moved:(()->Void)?
    var changed:(()->Void)?
    private var timer:DispatchWorkItem?
    private var request:Bool?
    private var center=CGPoint.zero
    private var bounds=CGRect.zero
    private var display = -1
    private let prefs:UserDefaults
    private var dockFraction:CGFloat?
    private var landing:DockBand.Landing?
    private var cachedBand:DockBand?
    private var cachedFootprint:ClosedRange<CGFloat>?
    private var dockEvent:DispatchWorkItem?
    var dockPosition:String? {landing?.location}
    var docked:Bool {dockFraction != nil}
    var diameter=CGFloat(ProgressStyle.defaultSize)
    var expanded:Bool {view.geometry?.steps.isEmpty==false}

    init(defaults:UserDefaults = .standard) {
        prefs=defaults
        view.enter={ [weak self] inside in self?.schedule(inside) }
        view.drag={ [weak self] point,finished in
            guard let self else {return}
            let cursor=NSEvent.mouseLocation
            guard let screen=NSScreen.screens.first(where:{$0.frame.contains(cursor)}) ??
                   self.panel.screen ?? NSScreen.main else {return}
            self.display=self.screenID(screen)
            self.move(to:point,pointer:cursor,work:screen.visibleFrame,band:DockGeometry.band(on:screen),
                      finished:finished,measure:DockGeometry.footprint)
        }
    }

    // Measure on entry and release, not on every mouse-drag event. Use the
    // pointer to detect the drop even if the mouse grabbed the rim of the hub.
    func move(to point:CGPoint,pointer:CGPoint,work:CGRect,band:DockBand?,finished:Bool,
              measure:(DockBand)->ClosedRange<CGFloat>?) {
        cancelHover()
        dockEvent?.cancel()
        moved?()
        if let band,band.captures(pointer,attached:landing?.location != "inward" && docked) {
            if finished || band != cachedBand {
                cachedBand=band
                cachedFootprint=measure(band)
            }
            dockFraction=band.fraction(pointer)
            dock(band,occupied:cachedFootprint,expanded:false)
        } else {
            cachedBand=nil
            dockFraction=nil
            landing=nil
            layout(center:point,area:Placement.usable(work),expanded:false)
        }
        if finished {
            cachedBand=nil
            remember()
            dockChanged()
        }
    }
    private func dock(_ band:DockBand,occupied:ClosedRange<CGFloat>?,expanded:Bool) {
        guard let dockFraction else {return}
        let target=band.landing(fraction:dockFraction,diameter:diameter,occupied:occupied)
        let changed=landing != target
        landing=target
        if changed || expanded != self.expanded {
            layout(center:target.center,area:target.area,expanded:expanded)
        }
    }
    private var screen:NSScreen? {
        NSScreen.screens.first(where:{screenID($0)==display}) ?? panel.screen ?? NSScreen.main
    }
    func dockChanged() {
        guard docked else {return}
        dockEvent?.cancel()
        // A single delayed response lets the system finish animating new icons.
        let job=DispatchWorkItem { [weak self] in
            guard let self,self.docked,!self.view.dragging,self.panel.isVisible else {return}
            self.refreshDock(expanded:self.expanded)
        }
        dockEvent=job
        DispatchQueue.main.asyncAfter(deadline:.now() + .milliseconds(450),execute:job)
    }
    func refreshDock(expanded:Bool) {
        guard docked,let screen else {return}
        if let band=DockGeometry.band(on:screen) {
            dock(band,occupied:DockGeometry.footprint(band),expanded:expanded)
        } else {
            landing=nil
            layout(center:center,area:Placement.usable(screen.visibleFrame),expanded:expanded)
        }
    }
    func toggleDock() {
        cancelHover()
        if docked {
            place(reset:true)
        } else if let screen,let band=DockGeometry.band(on:screen) {
            dockFraction=band.fraction(center)
            dock(band,occupied:DockGeometry.footprint(band),expanded:false)
        }
        remember()
    }
    private func screenID(_ screen:NSScreen)->Int {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.intValue ?? -1
    }
    private func cancelHover() {
        timer?.cancel()
        timer=nil
        request=nil
    }
    private func schedule(_ inside:Bool) {
        if inside==expanded {cancelHover();return}
        guard request != inside else {return}
        cancelHover()
        request=inside
        let job=DispatchWorkItem { [weak self] in
            guard let self,self.request==inside else {return}
            self.request=nil
            self.timer=nil
            if inside {
                guard self.canExpand?()==true,!self.view.content.tasks.isEmpty else {return}
                if self.docked {self.refreshDock(expanded:true);return}
            }
            self.layout(center:self.center,area:self.bounds,expanded:inside)
        }
        timer=job
        DispatchQueue.main.asyncAfter(deadline:.now() + .milliseconds(inside ? 110:240),execute:job)
    }
    func fold() {
        cancelHover()
        if expanded {layout(center:center,area:bounds,expanded:false)}
    }
    func update(_ data:OrbitContent,locked:Bool) {
        let redraw=expanded && view.content.tasks.count != data.tasks.count
        view.update(data,locked:locked)
        if redraw {layout(center:center,area:bounds,expanded:true)}
    }
    func place(reset:Bool=false) {
        cancelHover()
        dockEvent?.cancel()
        cachedBand=nil
        landing=nil
        let saved=reset ? nil:prefs.dictionary(forKey:"orbitAnchor")
        dockFraction=(saved?["dockFraction"] as? Double).flatMap {
            $0.isFinite && (0...1).contains($0) ? CGFloat($0):nil
        }
        let old=reset ? nil:prefs.dictionary(forKey:"anchor")
        let id=(saved ?? old)?["screen"] as? Int
        guard let screen=NSScreen.screens.first(where:{screenID($0)==id}) ?? NSScreen.main ?? NSScreen.screens.first else {return}
        display=screenID(screen)
        if docked,let band=DockGeometry.band(on:screen) {
            dock(band,occupied:DockGeometry.footprint(band),expanded:false)
            return
        }
        let area=Placement.usable(screen.visibleFrame)
        let x=(saved?["x"] as? Double) ?? (old?["centerX"] as? Double) ?? (old?["x"] as? Double) ?? 0.5
        let y=(saved?["y"] as? Double) ?? (1-min(0.5,(diameter/2+88)/area.height))
        let point=CGPoint(x:area.minX+(x.isFinite ? x:0.5)*area.width,
                          y:area.minY+(y.isFinite ? y:0.5)*area.height)
        layout(center:point,area:area,expanded:false)
    }
    func layout(center:CGPoint,area:CGRect,expanded:Bool) {
        guard area.width>=40 && area.height>=40 else {return}
        let plan=OrbitLayout(center:center,diameter:landing?.diameter ?? diameter,
                             count:expanded ? view.content.tasks.count:0,in:area)
        self.center=CGPoint(x:plan.hub.midX,y:plan.hub.midY)
        self.bounds=area
        view.position(plan)
        panel.placeStrip(plan.frame)
        panel.invalidateShadow()
        changed?()
    }
    func remember() {
        guard !bounds.isEmpty else {return}
        var anchor:[String:Any]=["screen":display,"x":Double((center.x-bounds.minX)/bounds.width),
                                  "y":Double((center.y-bounds.minY)/bounds.height)]
        if let dockFraction {
            anchor["dockFraction"]=Double(dockFraction)
        }
        prefs.set(anchor,forKey:"orbitAnchor")
    }
}
