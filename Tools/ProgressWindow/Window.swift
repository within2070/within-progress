import AppKit

@MainActor
final class FloatingPanel: NSPanel {
    override var canBecomeKey:Bool { false }
    override var canBecomeMain:Bool { false }
    init(title:String, view:NSView) {
        super.init(contentRect: view.frame, styleMask:[.borderless,.nonactivatingPanel],
                   backing:.buffered, defer:true)
        self.title=title
        self.contentView=view
        level = .floating
        isFloatingPanel=true
        becomesKeyOnlyIfNeeded=true
        isReleasedWhenClosed=false
        isOpaque=false
        hasShadow=true
        backgroundColor = .clear
        hidesOnDeactivate=false
        isMovableByWindowBackground=false
        isRestorable=false
        collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary,.ignoresCycle]
        animationBehavior = .none
        acceptsMouseMovedEvents=true
        isExcludedFromWindowsMenu=true
    }

    override func constrainFrameRect(_ frameRect:NSRect,to screen:NSScreen?) -> NSRect {
        if contentView is StripView || contentView is OrbitView {return frameRect}
        return super.constrainFrameRect(frameRect,to:screen)
    }

    // Window dimensions are determined exclusively by the layout, never by a drag.
    func placeStrip(_ rect:CGRect) {
        if minSize != rect.size || maxSize != rect.size {
            minSize = .zero
            maxSize = rect.size
            minSize = rect.size
        }
        setFrame(rect,display:true)
    }
}

// The source menu keeps only local project IDs. A stale selection is checked
// against the latest catalog again by ProjectFeed.pin before reading a note.
@MainActor
final class SourceMenu: NSObject {
    var select: ((String?)->Void)?
    func append(to menu:NSMenu, selection:Selection,catalog:Catalog,pinnedID:String?) {
        let title=NSMenuItem(title:(selection.pinned ? "已固定 · ":"当前 · ")+selection.title,action:nil,keyEquivalent:"")
        title.isEnabled=false
        menu.addItem(title)
        let follow=NSMenuItem(title:"跟随当前对话",action:#selector(use(_:)),keyEquivalent:"")
        follow.target=self
        follow.state=pinnedID==nil ? .on:.off
        menu.addItem(follow)
        let parent=NSMenuItem(title:"固定到项目",action:nil,keyEquivalent:"")
        let choices=NSMenu(title:"选择本机项目")
        choices.autoenablesItems=false
        for project in catalog.projects {
            let option=NSMenuItem(title:catalog.displayName(project),action:#selector(use(_:)),keyEquivalent:"")
            option.target=self
            option.representedObject=project.id
            option.state=project.id==pinnedID ? .on:.off
            choices.addItem(option)
        }
        parent.submenu=choices
        parent.isEnabled = !choices.items.isEmpty
        menu.addItem(parent)
    }
    @objc func use(_ sender:NSMenuItem) { select?(sender.representedObject as? String) }
}

@MainActor
final class WindowOwner: NSObject, NSWindowDelegate, NSMenuDelegate {
    static let showRequest=Notification.Name("local.within.progress.window.show")
    private var statusItem:NSStatusItem?
    private let statusMenu=NSMenu(title:"项目进度")
    private let strip=StripView(frame:CGRect(origin:.zero,size:StripSize.regular.size))
    private let sheet=Checklist(frame:CGRect(x:0,y:0,width:468,height:480))
    private lazy var stripPanel=FloatingPanel(title:"项目进度",view:strip)
    private let orbit=OrbitWindow()
    private var style=ProgressStyle.orbit
    private var panel:FloatingPanel {style == .orbit ? orbit.panel:stripPanel}
    private var selectedStep:Int?
    private lazy var details=FloatingPanel(title:"项目验收清单",view:sheet)
    private let prefs=UserDefaults.standard
    private var dimensions = StripDimensions.standard
    private var settings:SettingsPanel?
    private var lock=false
    private var goal=false
    private var mode=Visibility()
    private var disclosure=RevealState()
    private var reading:Reading = .loading
    private var pending:DispatchWorkItem?
    private var trackingItem:DispatchWorkItem?
    private var loadingHint:DispatchWorkItem?
    private var showLoading=false
    private var reposition:DispatchWorkItem?
    private var restoring=false, menuActive=false, closing=false
    private var feed:ProjectFeed?
    private let sourceMenu=SourceMenu()
    private var source=Selection.resolve(.unavailable,pinned:nil)
    private let lease:Lease
    private let clientID=ClientLifecycle.identifier
    private weak var contextMenu:NSMenu?

    init(lease:Lease) {
        self.lease=lease
        super.init()
    }

    func start(reader:Reader) {
        style=ProgressStyle.load(prefs)
        orbit.diameter=CGFloat(ProgressStyle.size(prefs))
        dimensions=StripDimensions.load(prefs)
        strip.diameter=CGFloat(dimensions.diameter)
        lock=prefs.bool(forKey:"lockPosition")
        mode.crossApp=prefs.bool(forKey:"allApps")
        installStatusItem()
        DistributedNotificationCenter.default().addObserver(self,selector:#selector(showRequested(_:)),
                    name:Self.showRequest,object:nil,suspensionBehavior:.deliverImmediately)
        strip.hover={ [weak self] inside in self?.hover(inside) }
        sheet.hover={ [weak self] inside in
            if self?.style == .strip {self?.hover(inside)}
        }
        strip.toggle.press={ [weak self] in self?.toggleTarget() }
        strip.pointChanged={ [weak self] index in self?.track(index) }
        strip.handle.beginDrag={ [weak self] event in self?.drag(event) }
        strip.toggle.beginDrag={ [weak self] event in self?.drag(event) }
        strip.handle.press={ [weak self] in self?.setLock(false) }
        strip.more.press={ [weak self] in self?.menu(nil) }
        strip.showMenu={ [weak self] event in self?.menu(event) }
        orbit.view.context=strip.showMenu
        orbit.view.activate={ [weak self] index in self?.openItem(index) }
        orbit.moved={ [weak self] in self?.conceal() }
        orbit.changed={ [weak self] in self?.report() }
        orbit.canExpand={ [weak self] in
            guard let self else {return false}
            return self.style == .orbit && self.panel.isVisible && !self.closing && !self.menuActive && !self.disclosure.visible
        }
        sheet.showMenu=strip.showMenu
        sheet.close.press={ [weak self] in self?.conceal() }
        place()
        stripPanel.delegate=self
        let center=NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didActivateApplicationNotification,
                     NSWorkspace.didLaunchApplicationNotification,NSWorkspace.didTerminateApplicationNotification,
                     NSWorkspace.didHideApplicationNotification,
                     NSWorkspace.didUnhideApplicationNotification,
                     NSWorkspace.activeSpaceDidChangeNotification,
                     NSWorkspace.didWakeNotification] {
            center.addObserver(self,selector:#selector(clientChanged(_:)),name:name,object:nil)
        }
        NotificationCenter.default.addObserver(self,selector:#selector(screensChanged),
            name:NSApplication.didChangeScreenParametersNotification,object:nil)
        let feed=ProjectFeed(original:reader)
        feed.changed={ [weak self] selection,reading,switched in
            self?.received(selection,reading,switched:switched)
        }
        self.feed=feed
        sourceMenu.select={ [weak feed] id in feed?.pin(id) }
        update()
        feed.start()
        syncVisibility()
    }

    static func statusImage() -> NSImage? {
        let icon=NSImage(systemSymbolName:"checkmark.circle",accessibilityDescription:"项目进度")?
            .withSymbolConfiguration(.init(pointSize:15,weight:.medium))
        icon?.isTemplate=true
        return icon
    }
    private func installStatusItem() {
        let item=NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
        item.autosaveName="WithinProgressMenu"
        item.isVisible=true
        if let button=item.button {
            if let image=Self.statusImage() {button.image=image}
            else {button.title="✓"}
            button.toolTip="项目进度 · 显示、移回屏幕或切换项目"
            button.setAccessibilityLabel("项目进度")
        }
        statusMenu.delegate=self
        statusMenu.autoenablesItems=false
        fillMenu(statusMenu,fromStatus:true)
        item.menu=statusMenu
        statusItem=item
    }
    @objc private func showRequested(_ notification:Notification) {
        DispatchQueue.main.async { [weak self] in self?.reopened() }
    }
    func reopened() {
        restorePanel(center:false)
        feed?.refresh()
    }
    private func restorePanel(center:Bool) {
        guard !closing else {return}
        mode.restore()
        if center { conceal();place(reset:true);remember() }
        if !menuActive { syncVisibility() }
        if panel.isVisible { panel.orderFrontRegardless() }
    }

    func stop() {
        guard !closing else {return}
        closing=true
        if menuActive {
            statusMenu.cancelTrackingWithoutAnimation()
            contextMenu?.cancelTrackingWithoutAnimation()
        }
        settings?.close()
        settings=nil
        DistributedNotificationCenter.default().removeObserver(self)
        if let statusItem { NSStatusBar.system.removeStatusItem(statusItem) }
        statusItem=nil
        NotificationCenter.default.removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        pending?.cancel();trackingItem?.cancel();reposition?.cancel();loadingHint?.cancel()
        if style == .orbit {orbit.fold()}
        remember()
        details.orderOut(nil)
        panel.orderOut(nil)
        stripPanel.delegate=nil
        feed?.stop()
        feed=nil
    }

    @objc private func clientChanged(_ notification:Notification) {
        guard !closing else {return}
        if style == .orbit {orbit.dockChanged()}
        if notification.name==NSWorkspace.didLaunchApplicationNotification ||
           notification.name==NSWorkspace.didTerminateApplicationNotification ||
           notification.name==NSWorkspace.didHideApplicationNotification {return}
        if notification.name==NSWorkspace.didActivateApplicationNotification {mode.changedApplication()}
        if notification.name==NSWorkspace.didWakeNotification { feed?.refresh() }
        else if notification.name==NSWorkspace.activeSpaceDidChangeNotification ||
                NSWorkspace.shared.frontmostApplication?.bundleIdentifier==clientID {feed?.recheckSelection()}
        DispatchQueue.main.async { [weak self] in self?.syncVisibility() }
    }

    private func syncVisibility() {
        guard !closing, !menuActive else { return }
        let ws=NSWorkspace.shared
        mode.clientRunning=ClientLifecycle.running
        mode.clientFrontmost=ws.frontmostApplication?.bundleIdentifier==clientID
        if mode.show && (reading != .loading || showLoading) {
            if !panel.isVisible {
                if style == .orbit {orbit.refreshDock(expanded:false)}
                panel.orderFrontRegardless()
                panel.invalidateShadow()
            }
        } else {
            conceal()
            disclosure.reset()
            if style == .orbit {orbit.fold()}
            panel.orderOut(nil)
        }
        report()
    }

    private func report() {
        guard !closing else {return}
        let isOrbit=style == .orbit
        let count=isOrbit ? orbit.view.content.tasks.count:strip.geometry(strip.bounds.size).grid.count
        let rows=isOrbit ? (orbit.view.geometry?.layers ?? 0):(count==0 ? 0:1)
        lease.publish(visible:panel.isVisible,crossApp:mode.crossApp,reading:reading,pinned:source.pinned,
                      statusItem:statusItem?.isVisible==true && statusItem?.button != nil,
                      hiddenByUser:mode.hiddenByUser,
                      orbit:isOrbit,expanded:isOrbit && orbit.expanded,
                      dockPosition:isOrbit ? orbit.dockPosition:nil,
                      grid:(count,rows,Int(panel.frame.width),Int(panel.frame.height)))
    }
    private func received(_ next:Selection,_ data:Reading,switched:Bool) {
        guard !closing else { return }
        if switched {
            if style == .orbit {orbit.fold()}
            conceal()
            sheet.clearProject()
        }
        source=next
        panel.title=source.title+" · 进度"
        details.title=source.title+" · 验收清单"
        reading=data
        // Suppress normal short transitions, but keep the window usable while
        // macOS waits for Documents access after an application update.
        loadingHint?.cancel()
        showLoading=false
        if data == .loading {
            let hint=DispatchWorkItem { [weak self] in
                guard let self,!self.closing,self.reading == .loading else {return}
                self.showLoading=true
                self.syncVisibility()
            }
            loadingHint=hint
            DispatchQueue.main.asyncAfter(deadline:.now() + .seconds(1),execute:hint)
        }
        update()
        syncVisibility()
        if data.note != nil {
            if disclosure.visible { reveal(locked:disclosure.locked) }
            else if disclosure.mayOpen { hover(true) }
        } else { conceal() }
        report()
    }
    private func update() {
        if style == .orbit {
            orbit.update(OrbitContent(project:source.title,reading:reading),locked:lock)
            return
        }
        strip.update(reading,showGoal:goal,lock:lock,project:source.title,pinned:source.pinned)
        if reading != .loading,let screen=panel.screen ?? NSScreen.main {
            let area=Placement.usable(screen.visibleFrame)
            if strip.fittedSize(dimensions,in:area) != panel.frame.size {place()}
        }
        strip.layoutSubtreeIfNeeded()
    }
    // Debounce only deliberate rests on an item. Crossing several rows on
    // the way to the checklist must not jump through every crossed entry.
    private func track(_ index:Int?) {
        trackingItem?.cancel()
        guard !closing,disclosure.visible,!menuActive else {return}
        guard let index else {sheet.focus(nil);return}
        let job=DispatchWorkItem { [weak self] in
            guard let self,!self.closing,self.disclosure.visible,self.strip.pointed==index else {return}
            self.sheet.focus(index)
        }
        trackingItem=job
        DispatchQueue.main.asyncAfter(deadline:.now() + .milliseconds(125),execute:job)
    }
    private func hover(_ inside:Bool) {
        guard style == .strip,!closing && !menuActive else { return }
        pending?.cancel()
        if inside { disclosure.enter() } else { disclosure.exit() }
        guard disclosure.mayOpen || disclosure.mayClose else { return }
        let job=DispatchWorkItem { [weak self] in
            guard let self,!self.closing,!self.menuActive else { return }
            if self.disclosure.mayOpen { self.reveal(locked:false) }
            else if self.disclosure.mayClose { self.conceal() }
        }
        pending=job
        DispatchQueue.main.asyncAfter(deadline:.now() + .milliseconds(inside ? 200:300),execute:job)
    }

    private func openItem(_ index:Int?) {
        guard style == .orbit,!closing else {return}
        if reading.note==nil {feed?.refresh();return}
        if disclosure.visible && index==nil {conceal();return}
        selectedStep=index
        reveal(locked:true)
    }
    private func reveal(locked:Bool) {
        if style == .orbit {orbit.fold()}
        guard let note=reading.note,panel.isVisible,let screen=panel.screen ?? NSScreen.main else { return }
        pending?.cancel()
        let frame=Placement.details(near:panel.frame,in:Placement.usable(screen.visibleFrame))
        guard frame.height>Paint.headerHeight+Paint.footerHeight+32 else { return }
        disclosure.reveal(locked:locked)
        details.setFrame(frame,display:false)
        sheet.display(note,locked:locked,project:source.title,pinned:source.pinned,
                      individual:style == .orbit)
        sheet.layoutSubtreeIfNeeded()
        sheet.focus(style == .orbit ? selectedStep:strip.pointed)
        if !details.isVisible {
            details.orderFrontRegardless()
            details.invalidateShadow()
        }
    }
    private func conceal() {
        selectedStep=nil
        pending?.cancel()
        trackingItem?.cancel()
        if disclosure.visible {sheet.focus(nil)}
        disclosure.close()
        if details.isVisible { details.orderOut(nil) }
    }
    private func toggleTarget() {
        conceal()
        if reading.note == nil { feed?.refresh();return }
        goal.toggle()
        update()
        report()
    }
    private func setLock(_ value:Bool) {
        lock=value
        prefs.set(lock,forKey:"lockPosition")
        update()
    }
    private func drag(_ event:NSEvent) {
        guard !lock else { return }
        conceal()
        panel.performDrag(with:event)
    }

    private func screenID(_ screen:NSScreen) -> Int {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.intValue ?? -1
    }
    private func frame(_ rect:CGRect) {
        restoring=true
        panel.placeStrip(rect)
        strip.layoutSubtreeIfNeeded()
        panel.invalidateShadow()
        restoring=false
    }
    private func place(reset:Bool=false) {
        if style == .orbit {orbit.place(reset:reset);return}
        guard let fallback=NSScreen.main ?? NSScreen.screens.first else { return }
        func size(_ area:CGRect)->CGSize {
            strip.fittedSize(dimensions,in:area)
        }
        if !reset,let position=prefs.dictionary(forKey:"anchor"),
           let display=position["screen"] as? Int,
           let screen=NSScreen.screens.first(where:{screenID($0)==display}),
           let x=position["x"] as? Double, let y=position["y"] as? Double,x.isFinite,y.isFinite {
            let area=Placement.usable(screen.visibleFrame)
            let s=size(area)
            let legacyWidth=min(area.width,dimensions.size.width)
            let oldCenter=area.minX+x*(area.width-legacyWidth)+legacyWidth/2
            let relative=position["centerX"] as? Double
            let center=relative.flatMap {$0.isFinite ? area.minX+$0*area.width:nil} ?? oldCenter
            let point=CGPoint(x:center-s.width/2,y:area.minY+y*(area.height-s.height))
            frame(Placement.strip(CGRect(origin:point,size:s),in:area))
        } else {
            let area=Placement.usable(fallback.visibleFrame)
            frame(Placement.initial(size(area),in:area))
        }
    }
    private func remember() {
        if style == .orbit {orbit.remember();return}
        guard let screen=panel.screen ?? NSScreen.main else {return}
        let area=Placement.usable(screen.visibleFrame)
        let safe=Placement.strip(CGRect(origin:panel.frame.origin,size:strip.fittedSize(dimensions,in:area)),in:area)
        if safe != panel.frame && !closing { frame(safe) }
        let x=safe.width>=area.width ? 0.5:(safe.minX-area.minX)/(area.width-safe.width)
        let centerX=(safe.midX-area.minX)/max(1,area.width)
        let y=(safe.minY-area.minY)/max(1,area.height-safe.height)
        prefs.set(["screen":screenID(screen),"x":Double(x),"y":Double(y),"centerX":Double(centerX)] as [String:Any],forKey:"anchor")
    }
    func windowDidMove(_ notification: Notification) {
        guard style == .strip,!restoring && !closing else { return }
        conceal()
        reposition?.cancel()
        let job=DispatchWorkItem { [weak self] in self?.remember() }
        reposition=job
        DispatchQueue.main.asyncAfter(deadline:.now() + .milliseconds(180),execute:job)
    }
    @objc private func screensChanged() {
        guard !closing else { return }
        conceal()
        place()
        syncVisibility()
    }

    private func setStyle(_ next:ProgressStyle,showGoal:Bool=false) {
        conceal()
        disclosure.reset()
        reposition?.cancel()
        if style == .orbit {orbit.fold()}
        remember()
        if style != next {panel.orderOut(nil)}
        style=next
        goal=showGoal && style == .strip
        prefs.set(style.rawValue,forKey:ProgressStyle.key)
        panel.title=source.title+" · 进度"
        update()
        place()
        syncVisibility()
    }

    private func editDimensions() {
        guard !closing else {return}
        let editor=settings ?? SettingsPanel()
        settings=editor
        editor.prepare(dimensions,style:style,hubSize:Int(orbit.diameter)) { [weak self] value,next,hubSize in
            guard let self,!self.closing else {return}
            self.dimensions=value
            value.save(self.prefs)
            self.prefs.set(hubSize,forKey:ProgressStyle.sizeKey)
            self.orbit.diameter=CGFloat(hubSize)
            self.strip.diameter=CGFloat(value.diameter)
            self.strip.resetGrid()
            self.setStyle(next,showGoal:self.goal)
        }
        if !editor.isVisible {editor.center()}
        editor.makeKeyAndOrderFront(nil)
    }

    private enum Action:Int {
        case show, hide, radial, progress, target, list, client, all, settings, dock, lock, reset, refresh, quit
    }
    func menuNeedsUpdate(_ menu:NSMenu) {
        guard menu===statusMenu else {return}
        fillMenu(menu,fromStatus:true)
    }
    func menuWillOpen(_ menu:NSMenu) {
        if menu===statusMenu {pending?.cancel();menuActive=true}
    }
    func menuDidClose(_ menu:NSMenu) {
        guard menu===statusMenu else {return}
        DispatchQueue.main.async { [weak self] in self?.finishMenu() }
    }
    func fillMenu(_ m:NSMenu,fromStatus:Bool) {
        m.removeAllItems()
        m.autoenablesItems=false
        func item(_ name:String, _ action:Action, on:Bool=false,enabled:Bool=true) {
            let entry=NSMenuItem(title:name,action:#selector(choose(_:)),keyEquivalent:"")
            entry.tag=action.rawValue;entry.target=self;entry.state=on ? .on:.off
            entry.isEnabled=enabled
            m.addItem(entry)
        }
        if fromStatus {
            item("显示悬浮窗",.show)
            item("移回屏幕上方",.reset)
            item("隐藏悬浮窗",.hide,enabled:panel.isVisible)
            m.addItem(.separator())
        }
        if let feed {
            sourceMenu.append(to:m,selection:source,catalog:feed.catalog,pinnedID:feed.pinnedID)
        }
        m.addItem(.separator())
        item("圆形进度",.radial,on:style == .orbit)
        item("长条进度",.progress,on:style == .strip && !goal)
        item("长条 · 当前小目标",.target,on:style == .strip && goal)
        item(disclosure.locked ? "收起清单":"固定展开清单",.list,enabled:reading.note != nil && panel.isVisible)
        m.addItem(.separator())
        item("仅客户端在前台时显示",.client,on:!mode.crossApp)
        item("始终置顶",.all,on:mode.crossApp)
        item("设置…",.settings)
        if style == .orbit {
            item(orbit.docked ? "移回桌面":"停靠到程序坞旁",.dock,enabled:!lock)
        }
        item("锁定位置",.lock,on:lock)
        if !fromStatus { item("移回屏幕上方",.reset) }
        m.addItem(.separator())
        item("刷新便签",.refresh)
        if !fromStatus { item("隐藏悬浮窗",.hide) }
        item("退出项目进度",.quit)
    }
    private func menu(_ event:NSEvent?) {
        guard !closing,!menuActive else { return }
        pending?.cancel()
        menuActive=true
        let m=NSMenu(title:"项目进度")
        contextMenu=m
        fillMenu(m,fromStatus:false)
        if let event, let target=event.window?.contentView {
            NSMenu.popUpContextMenu(m,with:event,for:target)
        } else {
            m.popUp(positioning:nil,at:NSPoint(x:strip.bounds.maxX-28,y:strip.bounds.maxY),in:strip)
        }
        finishMenu()
    }
    private func finishMenu() {
        menuActive=false
        if style == .orbit {orbit.fold()}
        if !disclosure.locked { conceal() }
        disclosure.exit()
        syncVisibility()
    }
    @objc private func choose(_ sender:NSMenuItem) {
        guard !closing,let action=Action(rawValue:sender.tag) else {return}
        switch action {
        case .show:restorePanel(center:false)
        case .hide:mode.hide();conceal()
        case .radial:setStyle(.orbit)
        case .progress,.target:setStyle(.strip,showGoal:action == .target)
        case .list:
            if disclosure.locked {conceal()} else {reveal(locked:true)}
        case .client,.all:
            mode.setScope(all:action == .all)
            prefs.set(mode.crossApp,forKey:"allApps")
        case .settings:
            DispatchQueue.main.async { [weak self] in self?.editDimensions() }
        case .dock:
            guard style == .orbit,!lock else {return}
            conceal()
            orbit.toggleDock()
        case .lock:setLock(!lock)
        case .reset:restorePanel(center:true)
        case .refresh:feed?.refresh()
        case .quit:NSApplication.shared.terminate(nil)
        }
        if !menuActive {syncVisibility()}
    }
}
