import AppKit

@main @MainActor final class ProgressApp:NSObject,NSApplicationDelegate {
    private var owner:WindowOwner?
    private lazy var lifecycle=ClientLifecycle { [weak self] present in
        guard let self else {return}
        if present {
            let window=WindowOwner(lease:self.lease)
            self.owner=window
            window.start(reader:self.reader)
        } else {
            self.owner?.stop()
            self.owner=nil
            self.lease.publish(visible:false,crossApp:UserDefaults.standard.bool(forKey:"allApps"),
                               reading:.loading,clientRunning:false)
        }
    }
    private let lease:Lease
    private let reader:Reader
    init(_ lease:Lease,_ reader:Reader) { self.lease=lease;self.reader=reader;super.init() }
    static func main() {
        let args=Array(CommandLine.arguments.dropFirst())
        if args==["--status"] {
            if !Lease.check() {print("{\"running\":false}")}
            return
        }
        if args.count==1,["--login-status","--enable-login","--disable-login"].contains(args[0]) {
            let login=LoginItem.system
            do {
                if args[0] != "--login-status" {try login.apply(args[0]=="--enable-login")}
                print(login.read().rawValue)
            } catch {
                print(login.read().rawValue, error)
                exit(1)
            }
            return
        }
        guard let reader=Reader.bundled() else {exit(2)}
        if args==["--check-active"] {
            let catalog=(try? DesktopSelection.read(from:DesktopSelection.file)) ?? .unavailable
            let selected=Selection.resolve(catalog,pinned:nil)
            guard let root=selected.project?.noteDirectory else {
                print(selected.error ?? "多个根目录，无法确定唯一的便签")
                return
            }
            let value=Reader(root:root,script:reader.script).load()
            if let note=value.note {
                print("\(selected.title) · \(note.done)/\(note.total) · \(note.percentage)")
            } else {print("\(selected.title) · \(value.message)")}
            return
        }
        if args==["--check"] {
            let reading=reader.load()
            guard let n=reading.note else {
                FileHandle.standardError.write(Data((reading.message+"\n").utf8))
                exit(3)
            }
            print("\(reader.root.lastPathComponent) · \(n.done)/\(n.total) · \(n.percentage) · \(n.groups.count) 组")
            return
        }
        guard let lease=Lease() else {
            // Only one owner can present a panel across the project and cached copies.
            if Lease.check(quiet:true) {
                DistributedNotificationCenter.default().postNotificationName(
                    WindowOwner.showRequest,object:nil,userInfo:nil,deliverImmediately:true)
            }
            return
        }
        let application=NSApplication.shared
        application.setActivationPolicy(.accessory)
        let delegate=ProgressApp(lease,reader)
        application.delegate=delegate
        withExtendedLifetime(delegate) { application.run() }
    }
    func applicationDidFinishLaunching(_ notification:Notification) {
        lifecycle.start()
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool) -> Bool {
        lifecycle.refresh()
        owner?.reopened()
        return false
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication) -> Bool {false}
    func applicationWillTerminate(_ notification:Notification) {
        lifecycle.stop()
    }
}
