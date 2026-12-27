import AppKit

@main @MainActor struct LifecycleTests {
    static func main() {
        let center=NotificationCenter()
        var running=false
        var states=[Bool]()
        let lifecycle=ClientLifecycle(center:center,isPresent:{running}) {states.append($0)}
        lifecycle.start()
        lifecycle.start()
        precondition(states == [false])
        func notify(_ name:NSNotification.Name) {center.post(name:name,object:nil)}
        notify(NSWorkspace.didActivateApplicationNotification)
        notify(NSWorkspace.didWakeNotification)
        precondition(states == [false])
        running=true
        notify(NSWorkspace.didLaunchApplicationNotification)
        notify(NSWorkspace.didActivateApplicationNotification)
        notify(NSWorkspace.didTerminateApplicationNotification) // another process quit
        precondition(states == [false,true])
        running=false
        notify(NSWorkspace.didTerminateApplicationNotification)
        lifecycle.refresh() // manual request while Codex isn't running
        precondition(states == [false,true,false])
        running=true
        notify(NSWorkspace.sessionDidBecomeActiveNotification)
        notify(NSWorkspace.didWakeNotification)
        precondition(states == [false,true,false,true])
        lifecycle.stop()
        notify(NSWorkspace.didActivateApplicationNotification)
        precondition(states == [false,true,false,true,false])
        lifecycle.start()
        precondition(states.last==true && states.count==6)
        lifecycle.stop()
        print("PASS · cold login without Codex, launch, duplicate event, quit, manual reopen, resume and observer shutdown")
    }
}
