import AppKit

// Use the actual controls without showing the panel or touching app defaults.
@main @MainActor struct SettingsTests {
    static func main() throws {
        _=NSApplication.shared.setActivationPolicy(.prohibited)
        let suite="within.progress.test."+UUID().uuidString
        let prefs=UserDefaults(suiteName:suite)!
        defer {prefs.removePersistentDomain(forName:suite)}
        precondition(StripDimensions.load(prefs) == .standard)
        for (index,expected) in [(0,[368,36,14]),(1,[468,40,15]),(2,[554,46,16]),(5,[468,40,15])] {
            prefs.set(index,forKey:"stripSize")
            let value=StripDimensions.load(prefs)
            precondition([value.length,value.height,value.diameter] == expected)
        }
        prefs.set(["length":500,"height":33,"diameter":40],forKey:StripDimensions.key)
        precondition(StripDimensions.load(prefs) == .standard)
        prefs.set(true,forKey:"lockPosition")
        let chosen=StripDimensions(length:620,height:48,diameter:22)!
        chosen.save(prefs)
        precondition(StripDimensions.load(UserDefaults(suiteName:suite)!)==chosen && prefs.bool(forKey:"lockPosition"))

        let file=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {try? FileManager.default.removeItem(at:file)}
        let owner=WindowOwner(lease:Lease(at:file.path)!)
        for status in [true,false] {
            let menu=NSMenu()
            owner.fillMenu(menu,fromStatus:status)
            let titles=menu.items.map(\.title)
            precondition(titles.filter{$0=="设置…"}.count==1)
            precondition(menu.item(withTitle:"设置…")?.action != nil)
            precondition(menu.item(withTitle:"圆形进度")?.state == .on)
            precondition(menu.item(withTitle:"长条进度")?.state == .off)
            precondition(!titles.contains(where:{["大小","紧凑","标准","宽松"].contains($0)}))
        }
        var registration:LoginItem.State = .enabled
        var attempts=[Bool]()
        var approvals=false, fail=false, opens=0
        let item=LoginItem(read:{registration},change:{enabled in
            attempts.append(enabled)
            if fail {throw LoginItem.Failure.notApplied}
            registration=enabled ? (approvals ? .requiresApproval:.enabled):.disabled
        },openSettings:{opens+=1})
        precondition(ProgressStyle.load(prefs) == .orbit && ProgressStyle.size(prefs)==124)
        prefs.set(-1,forKey:ProgressStyle.sizeKey)
        precondition(ProgressStyle.size(prefs)==124)
        let editor=SettingsPanel(login:item)
        precondition(editor.canBecomeKey && !editor.styleMask.contains(.resizable) && !editor.isVisible)
        precondition(editor.inputs.count==3 && editor.steppers.count==3)
        let view=editor.contentView!
        for control in view.subviews {
            precondition(view.bounds.contains(control.frame))
        }
        if CommandLine.arguments.count>1 {
            for theme in ["light","dark"] {
                let appearance=NSAppearance(named:theme=="dark" ? .darkAqua:.aqua)!
                NSApp.appearance=appearance
                editor.appearance=appearance
                view.layoutSubtreeIfNeeded()
                let image=view.bitmapImageRepForCachingDisplay(in:view.bounds)!
                appearance.performAsCurrentDrawingAppearance {
                    view.cacheDisplay(in:view.bounds,to:image)
                }
                let output=URL(fileURLWithPath:CommandLine.arguments[1]).appendingPathComponent("settings-"+theme+".png")
                try image.representation(using:.png,properties:[:])!.write(to:output)
            }
        }
        var writes=0
        func prepare() {
            editor.prepare(StripDimensions.load(prefs),style:.strip,hubSize:124) { value,style,_ in
                precondition(style == .strip)
                writes+=1
                value.save(prefs)
            }
        }
        prepare()
        precondition(editor.validateDraft()==chosen && editor.preview.scale==1)
        editor.controlTextDidChange(Notification(name:NSControl.textDidChangeNotification,object:editor.inputs[0]))
        precondition(editor.preview.showGoal && editor.preview.scale<1)
        editor.controlTextDidChange(Notification(name:NSControl.textDidChangeNotification,object:editor.inputs[2]))
        precondition(!editor.preview.showGoal && editor.preview.scale==1)
        func click(_ b:NSControl) {
            precondition(b.sendAction(b.action,to:b.target))
        }
        for (i,s) in [(0,""),(0,"0"),(0,"279"),(0,"1921"),(0,"500.5"),(0,"-1"),
                      (1,"31"),(1,"121"),(2,"9"),(2,"49"),(2,"NaN"),(2,"41"),(2,"😀")] {
            editor.inputs[i].stringValue=s
            editor.controlTextDidChange(Notification(name:NSControl.textDidChangeNotification))
            precondition(editor.validateDraft()==nil && !editor.saveButton.isEnabled)
            precondition(!editor.message.stringValue.isEmpty && writes==0)
            editor.setDraft(chosen)
        }
        click(editor.resetButton)
        precondition(editor.validateDraft() == .standard && editor.preview.scale==1)
        click(editor.cancelButton)
        precondition(writes==0 && StripDimensions.load(prefs)==chosen)
        prepare()
        editor.inputs[0].stringValue=" ４８０ "
        editor.inputs[1].stringValue="46"
        editor.inputs[2].stringValue="19"
        precondition(editor.validateDraft()==StripDimensions(length:480,height:46,diameter:19))
        editor.steppers[2].integerValue=20
        click(editor.steppers[2])
        let changed=StripDimensions(length:480,height:46,diameter:20)!
        precondition(editor.preview.dimensions==changed && writes==0)
        click(editor.saveButton)
        precondition(writes==1 && StripDimensions.load(prefs)==changed)
        prepare()
        click(editor.resetButton)
        editor.close()
        precondition(writes==1 && StripDimensions.load(prefs)==changed)
        prepare()
        click(editor.resetButton)
        click(editor.saveButton)
        precondition(writes==2 && StripDimensions.load(prefs) == .standard)
        precondition(!editor.isVisible)
        precondition(attempts.isEmpty)
        prepare()
        precondition(editor.loginToggle.state == .on)
        editor.loginToggle.state = .off
        click(editor.cancelButton)
        precondition(attempts.isEmpty && writes==2)
        prepare()
        editor.loginToggle.state = .off
        click(editor.saveButton)
        precondition(attempts==[false] && registration == .disabled)
        prepare()
        editor.loginToggle.state = .on
        fail=true
        click(editor.saveButton)
        precondition(registration == .disabled && writes==3 && !editor.loginSettings.isHidden)
        fail=false
        approvals=true
        click(editor.saveButton)
        precondition(registration == .requiresApproval && writes==3 && editor.loginToggle.state == .mixed)
        click(editor.loginSettings)
        precondition(opens==1 && !editor.loginSettings.isHidden)
        click(editor.cancelButton)
        registration = .disabled
        approvals=false
        prepare()
        editor.loginToggle.state = .on
        click(editor.saveButton)
        precondition(attempts==[false,true,true,true] && registration == .enabled && writes==4)
        try item.apply(true)
        precondition(attempts.count==4)
        func prepareOrbit() {
            editor.prepare(chosen,style:ProgressStyle.load(prefs),hubSize:ProgressStyle.size(prefs)) {value,style,d in
                precondition(value==chosen)
                prefs.set(style.rawValue,forKey:ProgressStyle.key)
                prefs.set(d,forKey:ProgressStyle.sizeKey)
            }
        }
        prepareOrbit()
        precondition(editor.inputs.allSatisfy(\.isHidden) && !editor.hubInput.isHidden)
        precondition(editor.preview.style == .orbit && editor.hubInput.integerValue==124)
        for value in ["0","95","201","123.5","大"] {
            editor.hubInput.stringValue=value
            precondition(editor.validateDraft()==nil && !editor.saveButton.isEnabled)
        }
        editor.hubStepper.integerValue=150
        click(editor.hubStepper)
        precondition(editor.preview.hubDiameter==150)
        click(editor.cancelButton)
        precondition(ProgressStyle.size(prefs)==124)
        prepareOrbit()
        editor.hubInput.stringValue="１６０"
        precondition(editor.validateDraft()==chosen)
        editor.stylePicker.selectedSegment=1
        click(editor.stylePicker)
        precondition(editor.preview.style == .strip && editor.hubInput.isHidden && !editor.inputs[0].isHidden)
        click(editor.saveButton)
        precondition(ProgressStyle.size(prefs)==160 && ProgressStyle.load(prefs) == .strip)
        prepareOrbit()
        editor.stylePicker.selectedSegment=0
        click(editor.stylePicker)
        precondition(editor.hubInput.integerValue==160)
        click(editor.resetButton)
        click(editor.saveButton)
        precondition(ProgressStyle.size(prefs)==124 && ProgressStyle.load(prefs) == .orbit)
        print("PASS · default circle, style switch, independent sizes, validation, cancel and reset")
        print("PASS · login item enable, disable, cancel, idempotent save, failure, approval, external changes")
        print("PASS · settings-only menus, 3 inputs, preview, migration, validation, stepper, cancel/close, save and defaults")
    }
}
