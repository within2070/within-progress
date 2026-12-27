import Foundation
import Darwin

// All database accesses run on this private serial queue. Listen for file
// changes rather than polling the app or inspecting any chat body or screens.
final class CatalogMonitor: @unchecked Sendable {
    private let queue=DispatchQueue(label:"local.within.progress.selection",qos:.userInitiated)
    private let url:URL
    private let parent:URL
    private let wal:URL
    private var handles=[URL:any DispatchSourceFileSystemObject]()
    private var identities=[URL:Identity]()
    private var pending=false, stopped=false
    private var previous:Catalog?
    private let deliver:@Sendable (Catalog)->Void

    init(file:URL=DesktopSelection.file, deliver:@escaping @Sendable (Catalog)->Void) {
        url=file
        parent=file.deletingLastPathComponent()
        wal=URL(fileURLWithPath:file.path+"-wal")
        self.deliver=deliver
    }

    func refresh() { queue.async { [weak self] in self?.read(force:true) } }
    func stop() {
        queue.sync {
            stopped=true
            for handle in handles.values { handle.cancel() }
            handles.removeAll()
        }
    }
    private func attach(_ path:URL) {
        let info=Identity(path)
        if handles[path] != nil, identities[path]?.sameFile(as:info)==true {
            identities[path]=info
            return
        }
        handles.removeValue(forKey:path)?.cancel()
        identities[path]=info
        guard let info, path==parent ? info.directory : info.regular else {return}
        let fd=open(path.path,O_EVTONLY | O_CLOEXEC | O_NOFOLLOW | (path==parent ? O_DIRECTORY : 0))
        guard fd>=0 else {return}
        let handle=DispatchSource.makeFileSystemObjectSource(fileDescriptor:fd,eventMask:[.write,.rename,.delete,.extend,.revoke,.attrib],queue:queue)
        handle.setEventHandler { [weak self] in
            guard let self,!self.stopped else {return}
            if path==self.parent, self.identities[self.url]==Identity(self.url),
               self.identities[self.wal]==Identity(self.wal),
               self.identities[self.parent]?.sameFile(as:Identity(self.parent))==true {return}
            self.schedule()
        }
        handle.setCancelHandler { close(fd) }
        handles[path]=handle
        handle.resume()
    }

    // At most one queued read per burst. A busy transaction gets one short
    // retry. Further attempts require another event or a user refresh.
    private func schedule(retry:Bool=false) {
        guard !pending,!stopped else {return}
        pending=true
        queue.asyncAfter(deadline:.now() + .milliseconds(retry ? 150:85)) { [weak self] in
            guard let self else {return}
            self.pending=false
            self.read(force:false,retry:retry)
        }
    }
    private func read(force:Bool,retry:Bool=false) {
        guard !stopped else {return}
        for path in [parent,url,wal] { attach(path) }
        let catalog:Catalog
        do {
            guard handles[url] != nil,handles[parent] != nil else {throw ProjectError.read}
            catalog=try DesktopSelection.read(from:url)
        } catch {
            if !retry {schedule(retry:true);return}
            catalog = .unavailable
        }
        if force || catalog != previous {
            previous=catalog
            deliver(catalog)
        }
    }
}
