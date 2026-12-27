import Foundation

// Even an A -> B -> A round trip invalidates the first A result.
struct ProjectState {
    private(set) var selection=Selection.resolve(.unavailable,pinned:nil)
    private(set) var generation=0
    private(set) var reading=Reading.loading
    private(set) var owner=""
    mutating func select(_ source:Selection, owner nextOwner:String) -> Bool {
        let switched = selection.project != source.project || owner != nextOwner ||
                       selection.error != source.error || generation==0
        owner=nextOwner
        selection=source
        if switched {
            generation += 1
            reading=source.error.map(Reading.problem) ?? .loading
        }
        return switched
    }
    mutating func deliver(_ update:Reading, generation request:Int) -> Bool {
        guard generation==request && selection.project != nil else {return false}
        reading=update
        return true
    }
}

@MainActor final class ProjectFeed {
    private let original:Reader
    private let defaults:UserDefaults
    private let dbFile:URL
    private var events:CatalogMonitor?
    private var watch:NoteMonitor?
    private var stopped=false
    private var state=ProjectState()
    private var forceReload=false
    private(set) var pinnedID:String?
    private(set) var catalog=Catalog.unavailable
    var selection:Selection { state.selection }
    var reading:Reading { state.reading }
    var changed: ((Selection,Reading,Bool)->Void)?
    static let pinKey="fixedProgressProjectID"
    private static let manualID="within-local-binding"
    init(original:Reader, defaults:UserDefaults = .standard, file:URL=DesktopSelection.file) {
        self.original=original
        self.defaults=defaults
        dbFile=file
        if let id=defaults.string(forKey:Self.pinKey), UUID(uuidString:id) != nil || id==Self.manualID {
            pinnedID=id
        }
    }
    func start() {
        let events=CatalogMonitor(file:dbFile) { [weak self] next in
            DispatchQueue.main.async { [weak self] in self?.receive(next) }
        }
        self.events=events
        events.refresh()
    }
    func stop() {
        stopped=true
        events?.stop()
        events=nil
        // Never block the AppKit thread on an outstanding Documents permission prompt.
        watch?.cancel()
        watch=nil
    }
    func refresh() {
        forceReload=true
        events?.refresh()
    }
    func recheckSelection() {events?.refresh()}

    func pin(_ id:String?) {
        if let id {
            guard catalog.find(id) != nil else {return}
            defaults.set(id,forKey:Self.pinKey)
        } else {
            defaults.removeObject(forKey:Self.pinKey)
        }
        pinnedID=id
        route()
        // The fixed item already has a validated ID. Only returning to follow
        // needs a fresh route read in case a selection event is in flight.
        if id == nil { recheckSelection() }
    }

    private func receive(_ next:Catalog) {
        guard !stopped else {return}
        if next == .unavailable {
            // Manual fallback only. No implicit substitution for another project.
            let old=LocalProject(id:Self.manualID,name:original.root.lastPathComponent,roots:[original.root.path])
            catalog=Catalog(projects:[old],route:.unknown,owner:"")
        } else {
            catalog=next
            if pinnedID==Self.manualID, let known=next.projects.first(where:{$0.roots==[original.root.path]}) {
                pinnedID=known.id
                defaults.set(known.id,forKey:Self.pinKey)
            }
        }
        route()
    }
    private func route() {
        guard !stopped else {return}
        let next=Selection.resolve(catalog,pinned:pinnedID)
        let former=state.selection
        let switched=state.select(next,owner:catalog.owner)
        let reload=forceReload
        forceReload=false
        if !switched && (!reload || watch != nil) {
            if former != next { changed?(next,state.reading,false) }
            if reload {watch?.refresh()}
            return
        }
        watch?.cancel()
        watch=nil
        changed?(next,state.reading,true)
        guard let project=next.project else {return}
        let generation=state.generation
        guard let root=project.noteDirectory else {
            receiveNote(.problem("多个根目录，无法确定唯一的便签"),generation)
            return
        }
        let watch=NoteMonitor(Reader(root:root,script:original.script)) { [weak self] newNote in
            DispatchQueue.main.async { [weak self] in self?.receiveNote(newNote,generation) }
        }
        self.watch=watch
        watch.start()
    }
    private func receiveNote(_ update:Reading,_ generation:Int) {
        guard !stopped, state.deliver(update,generation:generation) else {return}
        changed?(state.selection,update,false)
    }
}
