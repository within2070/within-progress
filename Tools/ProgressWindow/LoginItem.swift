import ServiceManagement

// The system registration is the source of truth. Never re-enable an item on launch.
@MainActor
struct LoginItem {
    enum State:String {
        case enabled, disabled, requiresApproval, unavailable
    }
    enum Failure:Error { case needsApproval, notApplied }
    var read:()->State
    var change:(Bool)throws->Void
    var openSettings:()->Void

    static let system=LoginItem(read:{
        switch SMAppService.mainApp.status {
        case .enabled:return .enabled
        case .notRegistered:return .disabled
        case .requiresApproval:return .requiresApproval
        case .notFound:return .unavailable
        @unknown default:return .unavailable
        }
    },change:{ enabled in
        if enabled {try SMAppService.mainApp.register()}
        else {try SMAppService.mainApp.unregister()}
    },openSettings:{SMAppService.openSystemSettingsLoginItems()})

    func apply(_ enabled:Bool) throws {
        let expected:State=enabled ? .enabled:.disabled
        let initial=read()
        if initial==expected {return}
        if enabled && initial == .requiresApproval {throw Failure.needsApproval}
        do {try change(enabled)}
        catch {
            let status=read()
            if status==expected {return}
            if status == .requiresApproval {throw Failure.needsApproval}
            throw error
        }
        let actual=read()
        if actual == .requiresApproval {throw Failure.needsApproval}
        guard actual==expected else {throw Failure.notApplied}
    }
}
