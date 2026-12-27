import Foundation
import SQLite3

// Fixture databases and preferences only. The production adapter has no SQL writes.
private final class Desktop {
    let url:URL
    let handle:OpaquePointer
    let a=UUID().uuidString, b=UUID().uuidString, empty=UUID().uuidString
    let first=UUID().uuidString, second=UUID().uuidString, third=UUID().uuidString
    let folder:URL
    let user="fixture-owner"
    init(_ directory:URL,wall:Bool=false) throws {
        folder=directory
        url=directory.appendingPathComponent("test.sqlite")
        var raw:OpaquePointer?
        precondition(sqlite3_open(url.path,&raw)==SQLITE_OK)
        handle=raw!
        sqlite3_busy_timeout(handle,500)
        if wall {exec("PRAGMA journal_mode=WAL")}
        exec("CREATE TABLE settings (scope TEXT,key TEXT,value TEXT,PRIMARY KEY(scope,key))")
        for dir in ["alpha","beta","empty"] {
            try FileManager.default.createDirectory(at:folder.appendingPathComponent(dir),withIntermediateDirectories:true)
        }
        set("electron-renderer-content-owner",user)
        register()
        set("project-order",[a,b,empty])
        set("thread-project-membership-host-ids",[first:"local",second:"local",third:"local"])
        set("thread-project-assignments",[
            first:["projectKind":"local","projectId":a],second:["projectKind":"local","projectId":b],
            third:["projectKind":"local","projectId":empty]])
        select(first,row:a)
        set("desktop-last-route-v1","/local/"+second,"electron-owner-atoms:wrong-owner")
        try note("alpha",1,3,"甲")
        try note("beta",3,4,"乙")
    }
    deinit {sqlite3_close(handle)}
    func register(includeA:Bool=true, name:String="同名") {
        var entries=[String:Any]()
        for (id,part,label) in [(a,"alpha",name),(b,"beta","同名"),(empty,"empty","空项目")] {
            if !includeA && id==a {continue}
            entries[id]=["id":id,"name":label,"rootPaths":[folder.appendingPathComponent(part).path]]
        }
        set("local-projects",entries)
    }
    func exec(_ sql:String) {
        if sqlite3_exec(handle,sql,nil,nil,nil) != SQLITE_OK {
            print("fixture write",sql.prefix(90),url.path,sqlite3_extended_errcode(handle),String(cString:sqlite3_errmsg(handle)),sqlite3_system_errno(handle))
            exit(4)
        }
    }
    func set(_ key:String,_ obj:Any,_ scope:String="global") {
        let d=try! JSONSerialization.data(withJSONObject:obj,options:[.fragmentsAllowed])
        let json=String(decoding:d,as:UTF8.self).replacingOccurrences(of:"'",with:"''")
        exec("INSERT OR REPLACE INTO settings VALUES ('\(scope)','\(key)','\(json)')")
    }
    func select(_ tid:String,row:String?=nil) {
        let key="desktop-last-route-v1", scope="electron-owner-atoms:"+user
        if let row {
            set(key,["route":"/local/"+tid,"row":["sidebarThreadLocationId":"unified-project:"+row]],scope)
        } else { set(key,"/local/"+tid,scope) }
    }
    func note(_ name:String,_ d:Int,_ n:Int,_ label:String) throws {
        let completed=String(repeating:"- [x] 已验证\n",count:d)
        let remaining=String(repeating:"* [ ] 待核验\n",count:n-d)
        try ("# 项目\n**当前任务**：进行中 · "+label+"。说明\n## 步骤\n"+completed+remaining)
            .write(to:folder.appendingPathComponent(name+"/PROGRESS.md"),atomically:true,encoding:.utf8)
    }
    func read() throws -> Catalog {try DesktopSelection.read(from:url)}
}

@main @MainActor struct ProjectTests {
    static func main() async throws {
        let fs=FileManager.default
        // /var is a symlink on macOS. The shipping SQLite reader rejects
        // symlink traversal for all path components, including fixture parents.
        let systemTemp=fs.temporaryDirectory.path
        let privateTemp=systemTemp.hasPrefix("/var/") ? "/private"+systemTemp:systemTemp
        let temp=URL(fileURLWithPath:privateTemp,isDirectory:true).appendingPathComponent("projects-"+UUID().uuidString)
        try fs.createDirectory(at:temp,withIntermediateDirectories:true)
        defer {try? fs.removeItem(at:temp)}
        let script=URL(fileURLWithPath:CommandLine.arguments[1])
        let d=try Desktop(temp)
        let initial=try d.read()
        precondition(initial.projects.count==3 && initial.current?.id==d.a)
        precondition(initial.displayName(initial.projects[0]) != initial.displayName(initial.projects[1]))
        d.select(d.second)
        let second=try d.read()
        precondition(second.current?.id==d.b)
        d.select(d.first,row:d.b)
        let mismatch=try d.read()
        precondition(mismatch.route == .unknown)
        d.select(d.first)
        d.set("thread-project-membership-host-ids",[d.first:"remote"])
        let remote=try d.read()
        precondition(remote.route == .noProject)
        d.set("thread-project-membership-host-ids",[d.first:"local",d.second:"local",d.third:"local"])
        d.set("projectless-thread-ids",[d.first])
        let projectless=try d.read()
        precondition(projectless.route == .noProject)
        d.set("projectless-thread-ids",[] as [String])
        d.set("desktop-last-route-v1","/cloud/"+d.second,"electron-owner-atoms:"+d.user)
        let cloud=try d.read()
        precondition(cloud.route == .noProject)
        d.set("electron-renderer-content-owner","no-route")
        let unknown=try d.read()
        precondition(unknown.route == .unknown && unknown.projects.count==3)
        d.set("electron-renderer-content-owner",d.user)
        d.select(d.first,row:d.a)
        var model=ProjectState()
        let a=Selection.resolve(initial,pinned:nil),b=Selection.resolve(second,pinned:nil)
        precondition(model.select(a,owner:d.user))
        let stale=model.generation
        precondition(model.select(b,owner:d.user))
        precondition(!model.deliver(.problem("old"),generation:stale))
        precondition(model.select(a,owner:d.user))
        precondition(!model.deliver(.problem("old"),generation:stale) && model.reading == .loading)
        let roots=LocalProject(id:d.a,name:"双目录",roots:[temp.appendingPathComponent("alpha").path,temp.appendingPathComponent("beta").path])
        precondition(roots.noteDirectory==nil)
        print("PASS · both route shapes, same-name projects, remote, account scope, conflict, no project, multi-root ambiguity, late A/B/A")

        let suite="local.within.tests."+UUID().uuidString
        let prefs=UserDefaults(suiteName:suite)!
        defer {prefs.removePersistentDomain(forName:suite)}
        let original=Reader(root:d.folder.appendingPathComponent("alpha"),script:script)
        let feed=ProjectFeed(original:original,defaults:prefs,file:d.url)
        let stream=AsyncStream<(Selection,Reading)>.makeStream()
        var it=stream.stream.makeAsyncIterator()
        feed.changed={selection,reading,_ in
            if reading != .loading { stream.continuation.yield((selection,reading)) }
        }
        func verify(_ id:String?,_ pinned:Bool,_ count:Int?,_ goal:String?=nil) async {
            guard let (s,r)=await it.next(isolation:MainActor.shared) else {fatalError("no update")}
            precondition(s.project?.id==id && s.pinned==pinned && r.note?.done==count,"unexpected selection or reading")
            if let goal {precondition(r.note?.goal==goal)}
            if id==d.empty && count==nil {precondition(r == .missing)}
        }

        feed.start()
        await verify(d.a,false,1,"甲")
        d.select(d.second)
        await verify(d.b,false,3,"乙")
        feed.pin(d.a)
        await verify(d.a,true,1,"甲")
        let restored=ProjectFeed(original:original,defaults:prefs,file:d.url)
        precondition(restored.pinnedID==d.a)
        d.select(d.third,row:d.empty)
        try d.note("beta",4,4,"未选中的乙")
        try d.note("alpha",2,3,"固定的甲")
        await verify(d.a,true,2,"固定的甲")
        try await Task.sleep(for:.milliseconds(210))
        precondition(feed.catalog.current?.id==d.empty && feed.selection.project?.id==d.a)
        feed.pin(nil)
        await verify(d.empty,false,nil)
        precondition(prefs.string(forKey:ProjectFeed.pinKey)==nil)
        try d.note("empty",0,2,"新建")
        await verify(d.empty,false,0,"新建")
        d.select(d.first)
        await verify(d.a,false,2)
        feed.pin(d.a)
        await verify(d.a,true,2)
        d.register(name:"改名")
        await verify(d.a,true,2)
        precondition(feed.selection.title=="改名")
        d.register(includeA:false)
        await verify(nil,true,nil)
        precondition(feed.reading.note==nil && feed.pinnedID==d.a)
        d.register()
        await verify(d.a,true,2)
        d.select(d.second)
        try await Task.sleep(for:.milliseconds(210))
        feed.pin(nil)
        await verify(d.b,false,4)
        d.select(d.first,row:d.b)
        await verify(nil,false,nil)
        d.select(d.first)
        await verify(d.a,false,2)
        feed.stop()
        stream.continuation.finish()
        print("PASS · live A/B/C follow, pin persistence, inactive note edits, unpin, missing and new note, rename, removal, recovery, invalidation")

        let alt=temp.appendingPathComponent("wal")
        try fs.createDirectory(at:alt,withIntermediateDirectories:true)
        let wal=try Desktop(alt,wall:true)
        let updates=AsyncStream<Catalog>.makeStream()
        let monitor=CatalogMonitor(file:wal.url) { updates.continuation.yield($0) }
        var next=updates.stream.makeAsyncIterator()
        monitor.refresh()
        let f=await next.next()
        precondition(f?.current?.id==wal.a)
        wal.select(wal.second)
        let l=await next.next()
        precondition(l?.current?.id==wal.b)
        monitor.stop()
        updates.continuation.finish()
        print("PASS · SQLite WAL navigation without polling")
    }
}
