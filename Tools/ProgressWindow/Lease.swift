import Foundation
import Darwin

// A cache copy and the in-project copy must never make two panels. The live
// record contains no task names, file locations or note content.
final class Lease {
    static var path: String {
        FileManager.default.temporaryDirectory.appendingPathComponent("local.within.progress.window.lock").path
    }
    private let fd:Int32
    init?(at path:String = Lease.path) {
        let f=open(path,O_RDWR|O_CREAT|O_CLOEXEC|O_NOFOLLOW|O_NONBLOCK,0o600)
        var st=stat()
        guard f >= 0 else { return nil }
        guard fstat(f,&st)==0,st.st_uid==getuid(),st.st_nlink==1,
              (st.st_mode & S_IFMT)==S_IFREG,flock(f,LOCK_EX|LOCK_NB)==0 else { close(f);return nil }
        fd=f
    }
    deinit { ftruncate(fd,0);close(fd) }
    func publish(visible:Bool,crossApp:Bool,reading:Reading,pinned:Bool=false,
                 statusItem:Bool=false,hiddenByUser:Bool=false,clientRunning:Bool=true,
                 orbit:Bool=false,expanded:Bool=false,dockPosition:String?=nil,
                 grid:(count:Int,rows:Int,width:Int,height:Int)?=nil) {
        var data:[String:Any]=[
            "pid":ProcessInfo.processInfo.processIdentifier,
            "clientRunning":clientRunning,"visible":visible, "alwaysOnTop":crossApp,
            "menuBar":statusItem, "hiddenByUser":hiddenByUser,
            "mode":pinned ? "pinned":"follow",
            "reading":!clientRunning ? "waitingForCodex":reading.note != nil ? "ok" : (reading == .loading ? "loading":(reading == .missing ? "missing":"unavailable")),
            "done":reading.note?.done ?? 0,"total":reading.note?.total ?? 0,
            "version":Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? ""
        ]
        if let grid {
            data["display"]=orbit ? "circle":"strip"
            data["dockPosition"]=dockPosition ?? "none"
            data["expanded"]=expanded
            data["circles"]=grid.count
            data["circleMode"]=grid.count==0 ? "none":(!orbit && reading.note?.grouped==true ? "stages":"items")
            data["rows"]=grid.rows
            data["width"]=grid.width
            data["height"]=grid.height
        }
        if let bytes=try? JSONSerialization.data(withJSONObject:data,options:.sortedKeys) {
            bytes.withUnsafeBytes { raw in
                if pwrite(fd,raw.baseAddress,raw.count,0)==raw.count {
                    ftruncate(fd,off_t(raw.count))
                }
            }
        }
    }
    static func check(at path:String = Lease.path,quiet:Bool=false) -> Bool {
        let f=open(path,O_RDONLY|O_NOFOLLOW|O_CLOEXEC|O_NONBLOCK)
        guard f>=0 else { return false }
        defer {close(f)}
        var st=stat()
        guard fstat(f,&st)==0,st.st_uid==getuid(),st.st_nlink==1,(st.st_mode & S_IFMT)==S_IFREG,
              flock(f,LOCK_SH|LOCK_NB) != 0, errno == EWOULDBLOCK else {return false}
        if quiet {return true}
        let data=FileHandle(fileDescriptor:f,closeOnDealloc:false).readData(ofLength:1024)
        if let object=try? JSONSerialization.jsonObject(with:data) as? [String:Any],
           object["pid"] != nil { FileHandle.standardOutput.write(data);print("") }
        else { print("{\"reading\":\"starting\"}") }
        return true
    }
}
