import Foundation
import Darwin

struct Entry: Decodable, Equatable, Sendable {
    let id: String
    let label: String
    let done: Bool
    var title: String {
        let first = label.prefix { $0 != "。" }
        return first.isEmpty ? label : String(first)
    }
}

struct Stage: Decodable, Equatable, Sendable {
    let name: String
    let items: [Entry]
    var count: Int { items.lazy.filter(\.done).count }
    var progress: Completion { Completion(done:count,total:items.count) }
}

struct Completion: Equatable, Sendable {
    let done, total:Int
    var complete:Bool {total>0 && done==total}
    var fraction:Double {total>0 ? Double(done)/Double(total):0}
    var percentage:String {
        guard total>0 else {return "—"}
        let tenths=Int((1000*Double(done)/Double(total)).rounded())
        if done>0 && tenths==0 {return "<0.1%"}
        if done<total && tenths==1000 {return "<100%"}
        return "\(tenths/10)" + (tenths%10==0 ? "":".\(tenths%10)") + "%"
    }
    var compact:String {
        let percent=Int((100*Double(done)/Double(max(1,total))).rounded())
        if done>0 && percent==0 {return "<1%"}
        if !complete && percent==100 {return ">99%"}
        return "\(percent)%"
    }
}

struct ProgressNote: Decodable, Equatable, Sendable {
    let total, done: Int
    let stamp, state, goal, task, next, blocker: String
    let groups: [Stage]
    var valid: Bool {
        total > 0 && groups.allSatisfy { !$0.items.isEmpty } &&
        total == groups.reduce(0) { $0 + $1.items.count } &&
        done == groups.reduce(0) { $0 + $1.count } && !goal.isEmpty
    }
    static let limit=20
    var percentage:String {Completion(done:done,total:total).percentage}
    var grouped:Bool {total>Self.limit}
    var circleCount:Int {grouped ? groups.count:total}
    // The ordered stages are exactly the ones listed in the expanded checklist.
    // Their percentages have individual denominators. Never average them.
    var circles:[Completion] {
        if grouped {return groups.map(\.progress)}
        return groups.flatMap { $0.items.map { Completion(done:$0.done ? 1:0,total:1) } }
    }
}

enum Reading: Equatable, Sendable {
    case loading
    case missing
    case ready(ProgressNote)
    case problem(String)
    var note: ProgressNote? {
        if case .ready(let value) = self { return value }
        return nil
    }
    var message: String {
        if case .missing = self { return "暂无进度便签" }
        if case .problem(let text) = self { return text }
        return "正在读取项目便签…"
    }
}

struct Reader: Sendable {
    let root: URL
    let script: URL
    var url: URL { root.appendingPathComponent("PROGRESS.md") }

    static func bundled(_ bundle: Bundle = .main) -> Reader? {
        #if WITHIN_DISTRIBUTION
        let script = bundle.bundleURL.appendingPathComponent("Contents/Helpers/WithinService")
        guard bundle.object(forInfoDictionaryKey:"WithinPortableProject") as? Bool == true,
              FileManager.default.isExecutableFile(atPath:script.path) else { return nil }
        #else
        guard bundle.object(forInfoDictionaryKey:"WithinPortableProject") as? Bool == true,
              let script=bundle.url(forResource:"progress",withExtension:"py") else {return nil}
        #endif
        let folder=bundle.bundleURL.resolvingSymlinksInPath().deletingLastPathComponent()
        let parent=folder.deletingLastPathComponent()
        if folder.lastPathComponent=="within-progress" && parent.lastPathComponent=="plugins" {
            return Reader(root:parent.deletingLastPathComponent(),script:script)
        }
        // Codex's cached copy must still correspond to the current installation.
        let manifest=folder.appendingPathComponent("mcp.json")
        guard let data=try? Data(contentsOf:manifest),data.count<65536,
              let object=try? JSONSerialization.jsonObject(with:data) as? [String:Any],
              let servers=object["mcpServers"] as? [String:Any],
              let service=servers["within_progress"] as? [String:Any],
              let env=service["env"] as? [String:String],
              let binding=env["WITHIN_PROGRESS_DIR"] else {return nil}
        let path=(binding as NSString).expandingTildeInPath
        guard path.hasPrefix("/"),!path.split(separator:"/").contains("..") else {return nil}
        let root=URL(fileURLWithPath:path,isDirectory:true)
        let source=root.appendingPathComponent("plugins/within-progress/mcp.json")
        // Foundation shortens /private/tmp and /private/var on macOS. Compare
        // POSIX canonical paths, as the project importer does when binding.
        guard let resolved=realpath(source.path,nil) else {return nil}
        defer {free(resolved)}
        guard String(cString:resolved)==source.path,
              (try? Data(contentsOf:source))==data else {return nil}
        return Reader(root:root,script:script)
    }

    // The parser is inside the signed bundle. No note content enters the
    // argument list. Never pass the inherited MCP environment to the reader.
    func load() -> Reading {
        guard let stamp = Identity(url) else {
            return errno == ENOENT ? .missing : .problem("无法访问项目便签")
        }
        guard stamp.regular, stamp.size > 0, stamp.size <= 2 * 1024 * 1024 else {
            return .problem("便签为空、过大或类型不符")
        }
        let task = Process(), pipe = Pipe()
        #if WITHIN_DISTRIBUTION
        task.executableURL = script
        task.arguments = ["--overlay-snapshot"]
        #else
        task.executableURL = URL(fileURLWithPath:"/usr/bin/python3")
        task.arguments = ["-I", "-B", script.path, "--overlay-snapshot"]
        #endif
        task.environment = ["LANG":"en_US.UTF-8", "WITHIN_PROGRESS_DIR": root.path]
        task.currentDirectoryURL = script.deletingLastPathComponent()
        task.standardInput = FileHandle.nullDevice
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        do {
            try task.run()
            let data = try pipe.fileHandleForReading.readToEnd() ?? Data()
            task.waitUntilExit()
            guard task.terminationStatus == 0 else { return .problem("便签读取器未能运行") }
            if (try? JSONDecoder().decode([String:String].self,from:data))?["error"]=="noChecklist" {
                return .problem("便签中没有可统计的复选框")
            }
            guard let note = try? JSONDecoder().decode(ProgressNote.self, from: data), note.valid else {
                return .problem("便签内容不完整，等待保存")
            }
            return .ready(note)
        } catch {
            return .problem("无法启动本机便签读取器")
        }
    }
}

struct Identity: Equatable, Sendable {
    let device: dev_t
    let inode: ino_t
    let mode: mode_t
    let size, mtime, mns, ctime, cns: Int64
    var regular: Bool { (mode & S_IFMT) == S_IFREG }
    var directory: Bool { (mode & S_IFMT) == S_IFDIR }
    init?(_ url: URL) {
        var s = stat()
        guard lstat(url.path, &s) == 0 else { return nil }
        device = s.st_dev
        inode = s.st_ino
        size = Int64(s.st_size)
        mode = s.st_mode
        mtime = Int64(s.st_mtimespec.tv_sec)
        mns = Int64(s.st_mtimespec.tv_nsec)
        ctime = Int64(s.st_ctimespec.tv_sec)
        cns = Int64(s.st_ctimespec.tv_nsec)
    }
    func sameFile(as other: Identity?) -> Bool { device == other?.device && inode == other?.inode }
}

// All mutable state is confined to queue. A directory source notices replacements
// and recreations; the file source handles edits in place. No periodic checks.
final class NoteMonitor: @unchecked Sendable {
    private let queue = DispatchQueue(label:"local.within.progress.notes", qos:.utility)
    private let reader: Reader
    private let deliver: @Sendable (Reading) -> Void
    private var directory, file: (any DispatchSourceFileSystemObject)?
    private var fileID, dirID, lastID: Identity?
    private var ticket = 0
    private var last: Reading?
    private var stopped = false
    init(_ reader: Reader, deliver: @escaping @Sendable (Reading) -> Void) {
        self.reader = reader
        self.deliver = deliver
    }
    func start() { refresh() }
    func cancel() {
        queue.async { [self] in invalidate() }
    }
    func refresh() {
        queue.async { [weak self] in
            guard let self, !self.stopped else { return }
            self.ticket += 1
            self.reload(force: true)
        }
    }
    func stop() { queue.sync { invalidate() } }
    private func invalidate() {
        stopped = true
        ticket += 1
        directory?.cancel()
        file?.cancel()
        file = nil
        directory = nil
    }

    private func watch(_ path: URL, folder: Bool) -> (any DispatchSourceFileSystemObject)? {
        let fd = open(path.path, O_EVTONLY | O_CLOEXEC | O_NOFOLLOW | (folder ? O_DIRECTORY : 0))
        guard fd >= 0 else { return nil }
        let s = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd,
            eventMask:[.write, .delete, .rename, .revoke, .attrib, .extend, .link], queue: queue)
        s.setEventHandler { [weak self] in self?.changed(folder: folder) }
        s.setCancelHandler { close(fd) }
        s.resume()
        return s
    }

    private func changed(folder: Bool) {
        guard !stopped else { return }
        if folder, directory != nil, dirID?.sameFile(as: Identity(reader.root)) == true,
           Identity(reader.url) == lastID { return }
        // A single save can emit several events before the new file is complete.
        ticket += 1
        let current = ticket
        queue.asyncAfter(deadline: .now() + .milliseconds(110)) { [weak self] in
            guard let self, !self.stopped, current == self.ticket else { return }
            self.reload(force: false)
        }
    }

    private func reload(force: Bool) {
        let root = Identity(reader.root)
        if directory == nil || dirID?.sameFile(as: root) != true {
            directory?.cancel()
            dirID = root
            directory = root?.directory == true ? watch(reader.root, folder: true) : nil
        }
        let before = Identity(reader.url)
        if file == nil || fileID?.sameFile(as: before) != true {
            file?.cancel()
            fileID = before
            file = before?.regular == true ? watch(reader.url, folder: false) : nil
        }
        if !force && before == lastID && last != nil && directory != nil && (before == nil || file != nil) { return }
        let result: Reading
        if root?.directory != true { result = .problem("项目目录不可用，请检查路径或权限") }
        else if directory == nil || (before?.regular == true && file == nil) { result = .problem("无法监听便签，请检查文稿权限") }
        else { result = reader.load() }
        guard before == Identity(reader.url) else {
            changed(folder: false)
            return
        }
        lastID = before
        if result != last || force {
            last = result
            deliver(result)
        }
    }
}
