import AppKit

// Preview uses exactly the same layout and drawing code as the floating strip.
@MainActor
final class StripPreview: NSView {
    var dimensions = StripDimensions.standard { didSet { needsDisplay=true } }
    override var isFlipped: Bool { true }
    private let example = ProgressNote(total:6,done:3,stamp:"",state:"进行中",goal:"核对项目进度与验收记录",
        task:"",next:"",blocker:"",groups:[Stage(name:"示例",items:(0..<6).map {
            Entry(id:"",label:"示例",done:$0<3)
        })])
    var style=ProgressStyle.orbit {didSet {needsDisplay=true}}
    var hubDiameter=CGFloat(ProgressStyle.defaultSize) {didSet {needsDisplay=true}}
    var showGoal=false {didSet {needsDisplay=true}}
    var stripSize:CGSize {
        Paint(self).fittedSize(dimensions,available:CGSize(width:1920,height:900),
                               project:"示例项目",pinned:false,note:showGoal ? nil:example)
    }
    var scale:CGFloat {
        min(1,(bounds.width-24)/stripSize.width,(bounds.height-20)/stripSize.height)
    }
    override func draw(_ dirtyRect:NSRect) {
        let paint=Paint(self)
        paint.box(bounds,12,paint.subtle,edge:paint.separator)
        guard let ctx=NSGraphicsContext.current?.cgContext,scale>0 else {return}
        if style == .orbit {
            let demo=OrbitContent.sample
            let space=CGRect(x:0,y:0,width:700,height:700)
            for expanded in [false,true] {
                let plan=OrbitLayout(center:CGPoint(x:350,y:350),diameter:hubDiameter,
                                     count:expanded ? demo.tasks.count:0,in:space)
                let x=bounds.width*(expanded ? 0.71:0.25)
                let factor=min(1,(bounds.height-36)/plan.frame.height)
                ctx.saveGState()
                ctx.translateBy(x:x-plan.localHub.midX*factor,y:(bounds.height-21)/2-plan.localHub.midY*factor)
                ctx.scaleBy(x:factor,y:factor)
                paint.orbit(plan,content:demo)
                ctx.restoreGState()
                paint.label(expanded ? "悬停展开":"项目总进度",CGRect(x:x-64,y:bounds.height-25,width:128,height:18),
                            paint.font(11.5,.medium),paint.muted,.center)
            }
            return
        }
        let size=stripSize
        ctx.saveGState()
        ctx.translateBy(x:bounds.midX-size.width*scale/2,y:bounds.midY-size.height*scale/2)
        ctx.scaleBy(x:scale,y:scale)
        paint.strip(size,reading:.ready(example),goal:showGoal,locked:false,project:"示例项目",
                    diameter:CGFloat(dimensions.diameter))
        ctx.restoreGState()
    }
}

@MainActor
private final class SettingsContent: NSView {
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect:NSRect) {
        NSColor.windowBackgroundColor.setFill()
        bounds.fill()
    }
}

@MainActor
final class SettingsPanel: NSPanel, NSTextFieldDelegate {
    private let fields = [(name:"小目标模式长度",range:StripDimensions.lengths),
                          (name:"条高",range:StripDimensions.heights),
                          (name:"进度圆圈直径",range:StripDimensions.diameters)]
    private(set) var inputs=[NSTextField]()
    private(set) var steppers=[NSStepper]()
    let preview=StripPreview(frame:NSRect(x:22,y:42,width:508,height:118))
    let message=NSTextField(labelWithString:"")
    let saveButton=NSButton(title:"保存",target:nil,action:nil)
    let cancelButton=NSButton(title:"取消",target:nil,action:nil)
    let resetButton=NSButton(title:"恢复默认值",target:nil,action:nil)
    let loginToggle=NSButton(checkboxWithTitle:"登录时自动启动",target:nil,action:nil)
    let loginHelp=NSTextField(labelWithString:"")
    let loginSettings=NSButton(title:"打开登录项…",target:nil,action:nil)
    private let login:LoginItem
    private var initialLogin:NSControl.StateValue = .off
    private let ratio=NSTextField(labelWithString:"")
    let stylePicker=NSSegmentedControl(labels:["圆形","长条"],trackingMode:.selectOne,target:nil,action:nil)
    let hubInput=NSTextField()
    let hubStepper=NSStepper()
    private var stripFields=[NSView]()
    private var hubFields=[NSView]()
    private var lastStrip=StripDimensions.standard
    private var lastHub=ProgressStyle.defaultSize
    private var style:ProgressStyle {stylePicker.selectedSegment==1 ? .strip:.orbit}
    private var commit: ((StripDimensions,ProgressStyle,Int) -> Void)?
    override var canBecomeKey:Bool {true}

    init(login:LoginItem = .system) {
        self.login=login
        let rect=NSRect(x:0,y:0,width:552,height:480)
        super.init(contentRect:rect,styleMask:[.titled,.closable,.nonactivatingPanel],
                   backing:.buffered,defer:true)
        title="进度悬浮窗设置"
        isReleasedWhenClosed=false
        isRestorable=false
        hidesOnDeactivate=false
        becomesKeyOnlyIfNeeded=false
        level = .floating
        collectionBehavior=[.moveToActiveSpace,.fullScreenAuxiliary]
        let page=SettingsContent(frame:rect)
        contentView=page

        func label(_ text:String,_ frame:NSRect,secondary:Bool=false) -> NSTextField {
            let label=NSTextField(labelWithString:text)
            label.frame=frame
            label.font = .systemFont(ofSize:secondary ? 12:13)
            label.textColor=secondary ? .secondaryLabelColor:.labelColor
            page.addSubview(label)
            return label
        }
        let titleLabel=label("显示方式",NSRect(x:24,y:16,width:112,height:20))
        stylePicker.frame=NSRect(x:341,y:10,width:189,height:28)
        stylePicker.setAccessibilityLabel("显示方式")
        stylePicker.target=self
        stylePicker.action = #selector(changeStyle)
        stylePicker.selectedSegment=0
        page.addSubview(stylePicker)
        titleLabel.font = .systemFont(ofSize:13,weight:.semibold)
        ratio.frame=NSRect(x:135,y:17,width:182,height:19)
        ratio.alignment = .right
        ratio.font = .systemFont(ofSize:12)
        ratio.textColor = .secondaryLabelColor
        page.addSubview(ratio)
        page.addSubview(preview)
        let firstStrip=page.subviews.count
        for (i,field) in fields.enumerated() {
            let y=CGFloat(181+i*42)
            _=label(field.name,NSRect(x:25,y:y+3,width:138,height:20))
            let hint="\(field.range.lowerBound)–\(field.range.upperBound) pt"
            _=label(hint,NSRect(x:175,y:y+4,width:156,height:19),secondary:true)
            let input=NSTextField(frame:NSRect(x:372,y:y,width:92,height:24))
            input.isEditable=true
            input.isSelectable=true
            input.alignment = .right
            input.font = .monospacedDigitSystemFont(ofSize:14,weight:.regular)
            input.delegate=self
            input.setAccessibilityLabel(field.name)
            input.setAccessibilityHelp(hint)
            inputs.append(input)
            page.addSubview(input)
            _=label("pt",NSRect(x:471,y:y+3,width:24,height:20),secondary:true)
            let control=NSStepper(frame:NSRect(x:503,y:y-2,width:21,height:28))
            control.minValue=Double(field.range.lowerBound)
            control.maxValue=Double(field.range.upperBound)
            control.increment=1
            control.valueWraps=false
            control.autorepeat=true
            control.tag=i
            control.setAccessibilityLabel("调整"+field.name)
            control.target=self
            control.action = #selector(step(_:))
            steppers.append(control)
            page.addSubview(control)
        }
        stripFields=Array(page.subviews.dropFirst(firstStrip))
        let firstHub=page.subviews.count
        _=label("主圈直径",NSRect(x:25,y:269,width:138,height:20))
        _=label("96–200 pt",NSRect(x:175,y:270,width:156,height:19),secondary:true)
        hubInput.frame=NSRect(x:372,y:266,width:92,height:24)
        hubInput.alignment = .right
        hubInput.font = .monospacedDigitSystemFont(ofSize:14,weight:.regular)
        hubInput.setAccessibilityLabel("主圈直径")
        hubInput.setAccessibilityHelp("96–200 pt")
        hubInput.delegate=self
        page.addSubview(hubInput)
        _=label("pt",NSRect(x:471,y:269,width:24,height:20),secondary:true)
        hubStepper.frame=NSRect(x:503,y:264,width:21,height:28)
        hubStepper.minValue=Double(ProgressStyle.range.lowerBound)
        hubStepper.maxValue=Double(ProgressStyle.range.upperBound)
        hubStepper.valueWraps=false
        hubStepper.increment=1
        hubStepper.target=self
        hubStepper.action = #selector(stepHub)
        hubStepper.setAccessibilityLabel("调整主圈直径")
        page.addSubview(hubStepper)
        hubFields=Array(page.subviews.dropFirst(firstHub))
        message.frame=NSRect(x:25,y:305,width:502,height:22)
        message.font = .systemFont(ofSize:12)
        page.addSubview(message)
        let divider=NSBox(frame:NSRect(x:22,y:336,width:508,height:1))
        divider.boxType = .separator
        page.addSubview(divider)
        loginToggle.frame=NSRect(x:22,y:349,width:280,height:24)
        loginToggle.target=self
        loginToggle.action = #selector(loginChanged)
        page.addSubview(loginToggle)
        loginHelp.frame=NSRect(x:43,y:378,width:482,height:24)
        loginHelp.font = .systemFont(ofSize:12)
        page.addSubview(loginHelp)
        loginSettings.frame=NSRect(x:408,y:345,width:128,height:32)
        loginSettings.bezelStyle = .rounded
        loginSettings.target=self
        loginSettings.action = #selector(openLoginSettings)
        page.addSubview(loginSettings)
        let line=NSBox(frame:NSRect(x:0,y:414,width:rect.width,height:1))
        line.boxType = .separator
        page.addSubview(line)
        func button(_ b:NSButton,x:CGFloat,width:CGFloat,action:Selector) {
            b.bezelStyle = .rounded
            b.frame=NSRect(x:x,y:430,width:width,height:32)
            b.target=self
            b.action=action
            page.addSubview(b)
        }
        button(resetButton,x:15,width:114,action:#selector(resetDraft))
        button(cancelButton,x:358,width:84,action:#selector(cancelChanges))
        button(saveButton,x:448,width:88,action:#selector(saveChanges))
        cancelButton.keyEquivalent="\u{1b}"
        saveButton.keyEquivalent="\r"
        initialFirstResponder=inputs[0]
        for i in 0..<(inputs.count-1) {inputs[i].nextKeyView=inputs[i+1]}
        inputs.last?.nextKeyView=saveButton
        setDraft(.standard)
        hubInput.integerValue=lastHub
        changeStyle()
        loadLogin()
    }

    private func loadLogin() {
        let state=login.read()
        initialLogin=state == .enabled ? .on:(state == .requiresApproval ? .mixed:.off)
        loginToggle.allowsMixedState=initialLogin == .mixed
        loginToggle.state=initialLogin
        loginChanged()
    }
    private func loginWarning(_ text:String) {
        loginSettings.isHidden=false
        loginHelp.textColor = .systemOrange
        loginHelp.stringValue=text
    }
    @objc private func openLoginSettings() {login.openSettings()}
    @objc private func loginChanged() {
        if loginToggle.state == .mixed {
            loginWarning("请在系统设置的登录项中允许“项目进度”启动。")
            return
        }
        loginSettings.isHidden=true
        loginHelp.textColor = .secondaryLabelColor
        loginHelp.stringValue="Codex 未运行时，悬浮窗和菜单栏图标都会隐藏。"
    }
    override func becomeKey() {
        super.becomeKey()
        if loginToggle.state==initialLogin {loadLogin()}
    }

    func prepare(_ current:StripDimensions,style:ProgressStyle,hubSize:Int,
                 onSave:@escaping (StripDimensions,ProgressStyle,Int)->Void) {
        guard !isVisible else {return}
        commit=onSave
        lastStrip=current
        lastHub=hubSize
        stylePicker.selectedSegment=style == .orbit ? 0:1
        changeStyle()
        loadLogin()
    }

    @objc private func changeStyle() {
        makeFirstResponder(nil)
        let circular=style == .orbit
        stripFields.forEach {$0.isHidden=circular}
        hubFields.forEach {$0.isHidden = !circular}
        preview.style=style
        preview.frame=NSRect(x:22,y:49,width:508,height:circular ? 197:111)
        ratio.isHidden=circular
        initialFirstResponder=circular ? hubInput:inputs[0]
        hubInput.integerValue=lastHub
        setDraft(lastStrip)
    }

    @objc private func stepHub() {
        let diameter=hubStepper.integerValue
        makeFirstResponder(nil)
        hubInput.integerValue=diameter
        validateDraft()
    }

    func setDraft(_ value:StripDimensions) {
        makeFirstResponder(nil)
        preview.showGoal=false
        for (field,n) in zip(inputs,[value.length,value.height,value.diameter]) {field.integerValue=n}
        validateDraft()
    }

    func controlTextDidChange(_ notification:Notification) {
        preview.showGoal=(notification.object as? NSTextField) === inputs[0]
        validateDraft()
    }

    func control(_ control:NSControl,textView:NSTextView,doCommandBy command:Selector) -> Bool {
        if command == #selector(NSResponder.insertNewline(_:)) {saveChanges();return true}
        if command == #selector(NSResponder.cancelOperation(_:)) {close();return true}
        return false
    }

    @discardableResult
    func validateDraft() -> StripDimensions? {
        func invalid(_ msg:String) -> StripDimensions? {
            saveButton.isEnabled=false
            message.stringValue=msg
            message.textColor = .systemRed
            return nil
        }
        if style == .orbit {
            let raw=hubInput.stringValue.trimmingCharacters(in:.whitespacesAndNewlines)
                .applyingTransform(.fullwidthToHalfwidth,reverse:false) ?? ""
            guard raw.allSatisfy({$0.isNumber}),let diameter=Int(raw),ProgressStyle.range.contains(diameter) else {
                return invalid("主圈直径请输入 96 到 200 之间的整数。")
            }
            hubStepper.integerValue=diameter
            lastHub=diameter
            preview.hubDiameter=CGFloat(diameter)
            saveButton.isEnabled=true
            message.textColor = .secondaryLabelColor
            message.stringValue="每个小目标对应一个圆。靠近屏幕边缘时，小圆向内侧展开。"
            return lastStrip
        }
        var values=[Int]()
        for (i,field) in fields.enumerated() {
            let raw=inputs[i].stringValue.trimmingCharacters(in:.whitespacesAndNewlines)
                .applyingTransform(.fullwidthToHalfwidth,reverse:false) ?? ""
            guard raw.allSatisfy({$0.isNumber}), let n=Int(raw), field.range.contains(n) else {
                return invalid("\(field.name)请输入 \(field.range.lowerBound) 到 \(field.range.upperBound) 之间的整数。")
            }
            steppers[i].integerValue=n
            values.append(n)
        }
        guard let value=StripDimensions(length:values[0],height:values[1],diameter:values[2]) else {
            return invalid("请将条高设为至少 \(values[2]+StripDimensions.verticalMargin) pt，或减小圆圈直径。")
        }
        saveButton.isEnabled=true
        message.textColor = .secondaryLabelColor
        message.stringValue="圆圈始终排成一行。按住 Option 拖动可查看屏幕外的部分。"
        lastStrip=value
        preview.dimensions=value
        ratio.stringValue=preview.scale<1 ? "按比例缩至 \(Int((preview.scale*100).rounded()))%":"实际大小"
        return value
    }

    @objc private func step(_ sender:NSStepper) {
        let value=sender.integerValue
        makeFirstResponder(nil)
        inputs[sender.tag].integerValue=value
        preview.showGoal=sender.tag==0
        validateDraft()
    }
    @objc private func resetDraft() {
        if style == .orbit {
            makeFirstResponder(nil)
            hubInput.integerValue=ProgressStyle.defaultSize
            validateDraft()
        } else {setDraft(.standard)}
    }
    @objc private func cancelChanges() {close()}
    override func cancelOperation(_ sender:Any?) {close()}
    @objc private func saveChanges() {
        guard let value=validateDraft() else {return}
        if loginToggle.state != initialLogin && loginToggle.state != .mixed {
            do {try login.apply(loginToggle.state == .on)}
            catch LoginItem.Failure.needsApproval {
                loadLogin()
                loginWarning("请在系统设置的登录项中允许“项目进度”启动。")
                return
            } catch {
                loginWarning("未能更改登录项。请检查系统设置后重试。")
                return
            }
        }
        commit?(value,style,lastHub)
        close()
    }
    override func close() {
        commit=nil
        super.close()
    }

    // A menu-bar accessory has no Edit menu to dispatch these shortcuts.
    override func performKeyEquivalent(with event:NSEvent) -> Bool {
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask)==[.command] {
            if event.charactersIgnoringModifiers=="w" {close();return true}
            if let editor=firstResponder as? NSTextView {
                switch event.charactersIgnoringModifiers {
                case "a":editor.selectAll(nil);return true
                case "x":editor.cut(nil);return true
                case "c":editor.copy(nil);return true
                case "v":editor.pasteAsPlainText(nil);return true
                case "z":editor.undoManager?.undo();return true
                default:break
                }
            }
        }
        return super.performKeyEquivalent(with:event)
    }
}
