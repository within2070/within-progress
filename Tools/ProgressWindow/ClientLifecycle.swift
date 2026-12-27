import AppKit

// Only this observer and the single-instance lease are needed while Codex is absent.
@MainActor
final class ClientLifecycle: NSObject {
    static let identifier="com.openai.codex"
    static var running:Bool {
        NSRunningApplication.runningApplications(withBundleIdentifier:identifier)
            .contains { !$0.isTerminated && $0.isFinishedLaunching }
    }

    private let center:NotificationCenter
    private let isPresent:()->Bool
    private let changed:(Bool)->Void
    private var active:Bool?
    init(center:NotificationCenter=NSWorkspace.shared.notificationCenter,
         isPresent:@escaping ()->Bool={ClientLifecycle.running},
         changed:@escaping (Bool)->Void) {
        self.center=center
        self.isPresent=isPresent
        self.changed=changed
    }
    func start() {
        guard active==nil else {return}
        for name in [NSWorkspace.didLaunchApplicationNotification,NSWorkspace.didTerminateApplicationNotification,
                     NSWorkspace.didActivateApplicationNotification,NSWorkspace.didWakeNotification,
                     NSWorkspace.sessionDidBecomeActiveNotification] {
            center.addObserver(self,selector:#selector(refresh),name:name,object:nil)
        }
        refresh()
    }
    @objc func refresh() {
        let present=isPresent()
        guard active != present else {return}
        active=present
        changed(present)
    }
    func stop() {
        center.removeObserver(self)
        if active==true {changed(false)}
        active=nil
    }
}
