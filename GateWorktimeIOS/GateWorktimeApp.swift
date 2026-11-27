import SwiftUI
import Foundation
import Combine

@main
struct GateWorktimeApp: App {
    @StateObject private var store = GateStore()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .environment(\.locale, Locale(identifier: "zh_CN"))
                .tint(.gateBlue)
        }
    }
}

struct GateStoreError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

@MainActor
final class GateStore: ObservableObject {
    @Published private(set) var archive = Archive()
    @Published private(set) var loadBlocked = false
    @Published var errorMessage: String?
    private let fileURL: URL

    init(storageURL: URL? = nil) {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        fileURL = storageURL ?? support.appendingPathComponent("GateWorktime", isDirectory: true).appendingPathComponent("archive.json")
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        do {
            archive = try Worktime.decode(Data(contentsOf: fileURL))
        } catch {
            loadBlocked = true
            errorMessage = "本机存档读取失败，原文件已保留。为避免覆盖，打卡与编辑暂时停用。请到设置导入有效备份恢复。\n\(error.localizedDescription)"
        }
    }

    private func persist(_ candidate: Archive, replacing: Bool = false) throws {
        guard !loadBlocked || replacing else {
            throw GateStoreError(message: "存档尚未恢复，请先在设置中导入有效备份。")
        }
        try Worktime.validate(candidate)
        let data = try Worktime.encode(candidate)
        let directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        if replacing && FileManager.default.fileExists(atPath: fileURL.path) {
            let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
            let backup = directory.appendingPathComponent("archive-before-import-\(stamp)-\(UUID().uuidString.prefix(8)).json")
            try Data(contentsOf: fileURL).write(to: backup, options: .atomic)
        }
        try data.write(to: fileURL, options: .atomic)
        archive = candidate
        loadBlocked = false
    }

    func addEntry(now: Date = Date()) throws {
        let day = Worktime.dayString(now)
        guard !archive.visits.contains(where: { $0.day == day && $0.end == nil }) else {
            throw GateStoreError(message: "今天已有进行中的进闸记录，请先出闸。")
        }
        var candidate = archive
        candidate.visits.append(Visit(day: day, start: Worktime.seconds(now), end: nil))
        try persist(candidate)
    }

    func finishEntry(now: Date = Date()) throws {
        let day = Worktime.dayString(now)
        guard let index = archive.visits.firstIndex(where: { $0.day == day && $0.end == nil }) else {
            throw GateStoreError(message: "今天没有进行中的记录，请先进行进闸打卡。")
        }
        var candidate = archive
        candidate.visits[index].end = Worktime.seconds(now)
        try persist(candidate)
    }

    func upsert(_ visit: Visit) throws {
        var candidate = archive
        if let index = candidate.visits.firstIndex(where: { $0.id == visit.id }) {
            candidate.visits[index] = visit
        } else {
            candidate.visits.append(visit)
        }
        try persist(candidate)
    }

    func delete(_ visit: Visit) throws {
        var candidate = archive
        candidate.visits.removeAll { $0.id == visit.id }
        try persist(candidate)
    }

    func setAnchor(_ value: Int) throws {
        var candidate = archive
        candidate.rules.anchor = value
        try persist(candidate)
    }

    func setWeekends(_ value: Bool) throws {
        var candidate = archive
        candidate.rules.weekends = value
        try persist(candidate)
    }

    func addExcluded(_ day: String) throws {
        var candidate = archive
        if !candidate.excluded.contains(day) { candidate.excluded.append(day) }
        candidate.excluded.sort()
        try persist(candidate)
    }

    func removeExcluded(_ day: String) throws {
        var candidate = archive
        candidate.excluded.removeAll { $0 == day }
        try persist(candidate)
    }

    func replace(with candidate: Archive) throws {
        try persist(candidate, replacing: true)
    }

    func perform(_ operation: () throws -> Void) {
        do { try operation() } catch { errorMessage = error.localizedDescription }
    }
}

extension Color {
    static let gateBlue = Color(red: 32.0 / 255, green: 95.0 / 255, blue: 220.0 / 255)
    static let gateBackground = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? .systemGroupedBackground : UIColor(red: 245.0 / 255, green: 248.0 / 255, blue: 1, alpha: 1)
    })
}
