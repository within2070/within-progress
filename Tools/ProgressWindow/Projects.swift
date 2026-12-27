import Foundation
import SQLite3

// Desktop routing is an optional, version-dependent source. This adapter
// reads only local project metadata. It must never modify Codex's settings.
struct LocalProject: Equatable, Sendable {
    let id: String
    let name: String
    let roots: [String]
    var noteDirectory:URL? {
        let paths=roots.map { URL(fileURLWithPath:$0,isDirectory:true) }
        if paths.count==1 { return paths.first }
        let matching=paths.filter { path in
            Identity(path)?.directory==true &&
            Identity(path.appendingPathComponent("PROGRESS.md"))?.regular==true
        }
        return matching.count==1 ? matching[0]:nil
    }
}

enum Route: Equatable, Sendable {
    case project(String)
    case noProject
    case unknown
}

struct Catalog: Equatable, Sendable {
    let projects: [LocalProject]
    let route: Route
    let owner: String
    static let unavailable = Catalog(projects: [],route: .unknown,owner: "")

    func find(_ id: String?) -> LocalProject? {
        projects.first { $0.id == id }
    }
    var current: LocalProject? {
        if case .project(let id) = route { return find(id) }
        return nil
    }
    func displayName(_ p: LocalProject) -> String {
        guard projects.contains(where:{ $0.id != p.id && $0.name == p.name }) else { return p.name }
        let leaf = p.roots.first.map { URL(fileURLWithPath:$0).lastPathComponent } ?? ""
        if !leaf.isEmpty && !projects.contains(where:{ $0.id != p.id && $0.name == p.name &&
            $0.roots.first.map { URL(fileURLWithPath:$0).lastPathComponent } == leaf }) {
            return "\(p.name) · \(leaf)"
        }
        return "\(p.name) · \(p.id.prefix(6))"
    }
}

private struct Registration: Decodable {
    let id: String
    let name: String?
    let rootPaths: [String]
    func local(key:String) -> LocalProject? {
        guard id == key, UUID(uuidString:id) != nil, !rootPaths.isEmpty else { return nil }
        var paths=[String]()
        for raw in rootPaths {
            let pieces=raw.split(separator:"/")
            guard raw.hasPrefix("/"), !raw.hasPrefix("//"), !pieces.isEmpty, !raw.contains("\0"),
                  !pieces.contains(".."), !pieces.contains(".") else { return nil }
            let path=URL(fileURLWithPath:raw,isDirectory:true).path
            if !paths.contains(path) { paths.append(path) }
        }
        let label = name?.components(separatedBy:.controlCharacters).joined(separator:" ")
            .trimmingCharacters(in:.whitespacesAndNewlines) ?? ""
        let title = label.isEmpty ? URL(fileURLWithPath:paths[0]).lastPathComponent:label
        return LocalProject(id:id,name:String(title.prefix(128)),roots:paths)
    }
}

private struct Membership: Decodable {
    let projectId: String?
    let projectKind: String?
}

private struct LastRoute: Decodable {
    struct Row: Decodable { let sidebarThreadLocationId:String? }
    let route:String
    let row:Row?
    private enum Keys:String,CodingKey { case route, row }
    init(from decoder:Decoder) throws {
        // Both shapes occur in the same macOS version. A direct navigation
        // can store the path alone, a sidebar navigation can include a row.
        if let path=try? decoder.singleValueContainer().decode(String.self) {
            route=path;row=nil
        } else {
            let keyed=try decoder.container(keyedBy:Keys.self)
            route=try keyed.decode(String.self,forKey:.route)
            row=try keyed.decodeIfPresent(Row.self,forKey:.row)
        }
    }
    var localThreadID:String? {
        guard route.hasPrefix("/local/") else { return nil }
        let id=String(route.dropFirst(7).prefix { !"?/#".contains($0) })
        return UUID(uuidString:id) == nil ? nil : id
    }
    var rowProject:String? {
        let prefix="unified-project:"
        guard let rowID=row?.sidebarThreadLocationId,rowID.hasPrefix(prefix) else {return nil}
        return String(rowID.dropFirst(prefix.count))
    }
}

enum ProjectError: Error { case read, busy }

private struct DesktopDatabase {
    private let values:[String:Data]
    private let routeScope:String?

    // One indexed SELECT gives a consistent snapshot and releases the read lock
    // before any JSON parsing or path handling. The connection cannot write.
    init(_ url:URL) throws {
        var handle:OpaquePointer?
        let flags=SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX | SQLITE_OPEN_PRIVATECACHE | SQLITE_OPEN_NOFOLLOW
        guard sqlite3_open_v2(url.path,&handle,flags,nil)==SQLITE_OK, let db=handle else {
            sqlite3_close(handle); throw ProjectError.read
        }
        defer {sqlite3_close(db)}
        sqlite3_busy_timeout(db,80)
        guard sqlite3_db_readonly(db,"main")==1,
              sqlite3_exec(db,"PRAGMA query_only=ON; PRAGMA trusted_schema=OFF",nil,nil,nil)==SQLITE_OK else {
            throw ProjectError.read
        }
        let sql="""
        SELECT scope,key,value FROM settings
        WHERE scope='global' AND key IN ('local-projects','project-order','electron-renderer-content-owner',
             'thread-project-membership-host-ids','projectless-thread-ids','thread-project-assignments')
        UNION ALL
        SELECT scope,key,value FROM settings
        WHERE key='desktop-last-route-v1'
          AND scope='electron-owner-atoms:' || (SELECT trim(value, char(34)) FROM settings
             WHERE scope='global' AND key='electron-renderer-content-owner' LIMIT 1)
        """
        var statement:OpaquePointer?
        let prepared=sqlite3_prepare_v2(db,sql,-1,&statement,nil)
        guard prepared==SQLITE_OK, let stmt=statement else {
            throw prepared == SQLITE_BUSY || prepared == SQLITE_LOCKED ? ProjectError.busy:.read
        }
        defer {sqlite3_finalize(stmt)}
        var picked=[String:Data]()
        var scope:String?
        while true {
            switch sqlite3_step(stmt) {
            case SQLITE_DONE:
                values=picked
                routeScope=scope
                return
            case SQLITE_BUSY,SQLITE_LOCKED: throw ProjectError.busy
            case SQLITE_ROW:
                guard let field=sqlite3_column_text(stmt,1),let origin=sqlite3_column_text(stmt,0) else {throw ProjectError.read}
                let key=String(cString:field)
                if key=="desktop-last-route-v1" {scope=String(cString:origin)}
                let n=Int(sqlite3_column_bytes(stmt,2))
                guard n>0, n<8*1024*1024, let bytes=sqlite3_column_blob(stmt,2),picked[key]==nil else {throw ProjectError.read}
                picked[key]=Data(bytes:bytes,count:n)
            default:throw ProjectError.read
            }
        }
    }
    func value<T:Decodable>(_ name:String,_ type:T.Type,scope:String="global") throws -> T? {
        if name=="desktop-last-route-v1",scope != routeScope {return nil}
        guard let data=values[name] else {return nil}
        return try JSONDecoder().decode(type,from:data)
    }
}

enum DesktopSelection {
    static var file:URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".codex",isDirectory:true)
            .appendingPathComponent(".codex-global-state.sqlite")
    }

    static func read(from url:URL) throws -> Catalog {
        let db=try DesktopDatabase(url)
        guard let records=try db.value("local-projects",[String:Registration].self) else {throw ProjectError.read}
        var projects=records.compactMap { $0.value.local(key:$0.key) }
        let order=(try? db.value("project-order",[String].self)) ?? []
        projects.sort {
            let a=order.firstIndex(of:$0.id) ?? Int.max, b=order.firstIndex(of:$1.id) ?? Int.max
            return a==b ? ($0.name,$0.id)<($1.name,$1.id):a<b
        }
        guard let owner=try db.value("electron-renderer-content-owner",String.self),!owner.isEmpty,
              owner.utf8.count<=128,owner.rangeOfCharacter(from:.controlCharacters)==nil else {
            return Catalog(projects:projects,route:.unknown,owner:"")
        }
        func result(_ route:Route) -> Catalog {Catalog(projects:projects,route:route,owner:owner)}
        guard let location=try? db.value("desktop-last-route-v1",LastRoute.self,scope:"electron-owner-atoms:"+owner) else {
            return result(.unknown)
        }
        guard let tid=location.localThreadID else { return result(.noProject) }
        let hosts=try db.value("thread-project-membership-host-ids",[String:String].self)
        if let host=hosts?[tid],host != "local" { return result(.noProject) }
        if let orphaned=try? db.value("projectless-thread-ids",[String].self),orphaned.contains(tid) {
            return result(.noProject)
        }
        let membership=try db.value("thread-project-assignments",[String:Membership].self)?[tid]
        if let membership, membership.projectKind != "local" { return result(.noProject) }
        let assigned=membership?.projectId
        let row=location.rowProject
        guard assigned==nil || row==nil || assigned==row else { return result(.unknown) }
        guard let id=assigned ?? row else {return result(.noProject)}
        guard projects.contains(where:{$0.id==id}) else {return result(.unknown)}
        return result(.project(id))
    }
}

struct Selection: Equatable,Sendable {
    let project:LocalProject?
    let pinned:Bool
    let title:String
    let error:String?

    static func resolve(_ catalog:Catalog, pinned pin:String?) -> Selection {
        if let id=pin {
            if let p=catalog.find(id) {return Selection(project:p,pinned:true,title:catalog.displayName(p),error:nil)}
            return Selection(project:nil,pinned:true,title:"已固定",error:catalog == .unavailable
                ? "项目目录暂不可用":"固定的项目已不可用，请重新选择")
        }
        switch catalog.route {
        case .project(let id):
            if let p=catalog.find(id) {return Selection(project:p,pinned:false,title:catalog.displayName(p),error:nil)}
            fallthrough
        case .unknown:
            return Selection(project:nil,pinned:false,title:"跟随对话",error:"无法确认当前项目，右键选择")
        case .noProject:
            return Selection(project:nil,pinned:false,title:"跟随对话",error:"当前对话没有本地项目")
        }
    }
}
