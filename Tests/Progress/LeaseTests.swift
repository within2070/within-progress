import Foundation
import Darwin

@main struct LeaseTests {
    static func main() {
        let path=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
        defer { unlink(path) }
        var holder:Lease?=Lease(at:path)
        precondition(holder != nil && Lease(at:path)==nil)
        holder?.publish(visible:false,crossApp:false,reading:.loading)
        precondition(Lease.check(at:path))
        holder=nil
        precondition(!Lease.check(at:path) && Lease(at:path) != nil)
        print("PASS · singleton across two local opens and reacquisition on exit")
    }
}
