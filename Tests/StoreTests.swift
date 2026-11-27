import Foundation

@main
struct StoreTests {
    @MainActor static var count = 0
    @MainActor static func check(_ ok: @autoclosure () -> Bool, _ label: String) {
        count += 1
        if !ok() { print("FAIL STORE: \(label)"); exit(1) }
    }
    @MainActor static func rejected(_ label: String, _ action: () throws -> Void) {
        count += 1
        do { try action(); print("FAIL STORE accepted: \(label)"); exit(1) } catch {}
    }
    @MainActor static func main() throws {
        let root = URL(fileURLWithPath:CommandLine.arguments[1]).appendingPathComponent(UUID().uuidString)
        let url = root.appendingPathComponent("archive.json")
        let store = GateStore(storageURL:url)
        let morning = Worktime.date("2026-11-26")!.addingTimeInterval(9*3600)
        try store.addEntry(now:morning)
        check(store.archive.visits.count == 1 && store.archive.visits[0].end == nil, "entry persisted")
        let id = store.archive.visits[0].id
        rejected("duplicate open") { try store.addEntry(now:morning.addingTimeInterval(3600)) }
        check(GateStore(storageURL:url).archive.visits[0].id == id, "relaunch restores entry")
        rejected("zero length finish") { try store.finishEntry(now:morning) }
        try store.finishEntry(now:morning.addingTimeInterval(3*3600))
        check(GateStore(storageURL:url).archive.visits[0].end == 43200, "exit persisted")
        let before = try Data(contentsOf:url)
        rejected("overlap edit") { try store.upsert(Visit(day:"2026-11-26",start:40000,end:50000)) }
        let after = try Data(contentsOf:url)
        check(before == after && store.archive.visits.count == 1, "failed edit leaves storage unchanged")
        try store.setAnchor(31)
        try store.setWeekends(false)
        try store.addExcluded("2026-11-27")
        let reloaded = GateStore(storageURL:url)
        check(reloaded.archive.rules.anchor == 31 && !reloaded.archive.rules.weekends && reloaded.archive.excluded == ["2026-11-27"], "rules exclusion persistence")
        try store.removeExcluded("2026-11-27")
        check(GateStore(storageURL:url).archive.excluded.isEmpty, "remove exclusion")
        let replacement = Archive(visits:[Visit(id:"backup",day:"2026-11-23",start:32400,end:64800)])
        try store.replace(with:replacement)
        check(GateStore(storageURL:url).archive.visits[0].id == "backup", "import atomic replacement")
        let backups = try FileManager.default.contentsOfDirectory(at:root,includingPropertiesForKeys:nil).filter { $0.lastPathComponent.hasPrefix("archive-before-import-") }
        check(backups.count == 1, "pre-import backup exists")
        let prior = try Worktime.decode(Data(contentsOf:backups[0]))
        check(prior.visits[0].id == id && prior.rules.anchor == 31, "pre-import backup preserves prior state")
        try store.delete(replacement.visits[0])
        check(GateStore(storageURL:url).archive.visits.isEmpty, "delete persists")
        let corrupt = Data("invalid JSON retained".utf8)
        try corrupt.write(to:url)
        let broken = GateStore(storageURL:url)
        check(broken.loadBlocked && broken.errorMessage != nil, "corruption blocks writes visibly")
        rejected("corrupt archive write") { try broken.addEntry(now:morning) }
        let kept = try Data(contentsOf:url)
        check(kept == corrupt, "corrupt bytes retained")
        try broken.replace(with:replacement)
        check(!broken.loadBlocked && GateStore(storageURL:url).archive.visits.count == 1, "validated import recovers corruption")
        let allBackups = try FileManager.default.contentsOfDirectory(at:root,includingPropertiesForKeys:nil).filter { $0.lastPathComponent.hasPrefix("archive-before-import-") }
        let keptCorrupt = try allBackups.map { try Data(contentsOf:$0) }.contains(corrupt)
        check(keptCorrupt, "corrupt original backup preserved")
        let blocker = root.appendingPathComponent("not-a-directory")
        try Data("block".utf8).write(to:blocker)
        let noWrite = GateStore(storageURL:blocker.appendingPathComponent("archive.json"))
        rejected("write failure") { try noWrite.addEntry(now:morning) }
        check(noWrite.archive.visits.isEmpty, "write failure leaves model unchanged")
        let overnight = GateStore(storageURL:root.appendingPathComponent("overnight.json"))
        try overnight.addEntry(now:morning.addingTimeInterval(-86400))
        try overnight.addEntry(now:morning)
        check(overnight.archive.visits.count == 2, "previous day open permits new day entry")
        print("PASS \(count) store checks: persistence, restart, import, recovery, failed writes")
    }
}
