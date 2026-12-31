import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct RunStatus {
    let file: String
    let label: String
    let fraction: Double
}

enum Panel: Identifiable {
    case password, options, add, assign
    var id: Self { self }
}

private final class Reporter {
    let files: [Input]
    let total: Int64
    let update: (RunStatus) -> Void
    var index = -1
    var done: Int64 = 0
    var last = -1.0
    init(_ files: [Input], total: Int64, update: @escaping (RunStatus) -> Void) {
        self.files = files
        self.total = total
        self.update = update
    }
    func begin(_ input: Input) {
        if index >= 0 { done += files[index].size }
        index += 1
        last = -1
    }
    func report(_ phase: Transfer.Phase, _ progress: Double) {
        let now = ProcessInfo.processInfo.systemUptime
        if progress > 0 && progress < 1 && now - last < 0.08 { return }
        last = now
        let item = files[index]
        let unit = (phase == .verify ? 0.5 : 0) + progress / 2
        let fraction = (Double(done) + Double(item.size) * unit) / Double(total)
        update(RunStatus(file: item.url.lastPathComponent,
                         label: "\(item.destination.label) ・ \(phase.rawValue)  (\(index + 1)/\(files.count))",
                         fraction: fraction))
    }
}

@MainActor
final class Model: ObservableObject {
    @Published private(set) var target: SSD?
    @Published private(set) var choices: [SSD] = []
    @Published var drive: URL?
    @Published var free: Int64?
    @Published var diskSize: Int64?
    @Published var sheet: Panel?
    @Published var issue: String?
    @Published var status: RunStatus?
    @Published var results = [Generation]()
    @Published var older = [Generation]()
    @Published var stopping = false
    @Published var encryptVault = true
    @Published var queue = Queue()
    @Published var names: [String] {
        didSet { defaults.set(names, forKey: "folders") }
    }
    @Published var remembered = false {
        didSet { if let target { defaults.set(remembered, forKey: key("remembered", target)) } }
    }
    private let defaults: UserDefaults
    private var history = History() {
        didSet { if let target { defaults.set(try? JSONEncoder().encode(history), forKey: key("history", target)) } }
    }
    private var current: Transfer?
    private var savedSources = [URL]()
    private(set) var unassigned: [URL] = []
    private(set) var pending: Batch?
    var busy: Bool { status != nil }
    var canStart: Bool { !busy && sheet == nil }
    var enough: Bool { free.map { $0 >= queue.required } == true }
    var capacity: String { free.map { "空き " + quantity($0) } ?? "" }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        names = (defaults.stringArray(forKey: "folders") ?? ["個人用","仕事用"]).filter(Destination.validName)
        if let id = defaults.string(forKey: "targetID"), !id.isEmpty {
            let disk = SSD(id: id, name: defaults.string(forKey: "targetName") ?? "登録済みドライブ")
            load(disk)
        }
    }

    // Preserve the original app's preferences on an upgraded Mac only.
    private func key(_ name: String, _ disk: SSD) -> String {
        defaults.string(forKey: "originalDriveID") == disk.id ? name : name + "." + disk.id
    }

    private func load(_ disk: SSD) {
        target = disk
        remembered = defaults.bool(forKey: key("remembered", disk))
        history = defaults.data(forKey: key("history", disk)).flatMap { try? JSONDecoder().decode(History.self, from: $0) } ?? History()
    }

    func chooseDrive(_ disk: SSD) {
        guard canStart, results.isEmpty else { return }
        guard disk.connected() != nil else { issue = "ドライブの接続を確認してください。"; refresh(); return }
        load(disk)
        defaults.set(disk.id, forKey: "targetID")
        defaults.set(disk.name, forKey: "targetName")
        refresh()
    }

    private func credentials() throws -> SecretStore {
        guard let target else { throw Problem("先に保存先のドライブを選択してください。") }
        return SecretStore(volumeID: target.id)
    }

    func forgetPassword() throws {
        try credentials().forget()
        remembered = false
    }

    func refresh() {
        choices = SSD.choices()
        let volume = target?.connected()
        if let actual = choices.first(where: { $0.id == target?.id }), actual != target {
            target = actual
            defaults.set(actual.name, forKey: "targetName")
        }
        drive = volume
        free = volume.flatMap(SSD.free)
        diskSize = volume.flatMap { (try? fm.attributesOfFileSystem(forPath: $0.path)[.systemSize] as? NSNumber)?.int64Value }
    }

    func addFolder(_ proposed: String) throws {
        let name = proposed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Destination.validName(name) else { throw Problem("記号や先頭のドットは避け、80文字以内で入力してください。") }
        guard !names.contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) else { throw Problem("同じ名前の保存先があります。") }
        names.append(name)
    }

    func browse(_ dest: Destination? = nil) {
        guard canStart else { NSSound.beep(); return }
        let panel = NSOpenPanel()
        panel.title = dest.map { "\($0.label) に追加" } ?? "バックアップするファイルを選択"
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        let vault = UTType(filenameExtension: "1pux") ?? .data
        panel.allowedContentTypes = dest == .vault ? [vault] : [.zip, vault]
        panel.prompt = "追加"
        if panel.runModal() == .OK { receive(panel.urls, at: dest) }
    }

    func receive(_ urls: [URL], at dest: Destination? = nil) {
        guard canStart else { NSSound.beep(); return }
        guard !urls.isEmpty else { return }
        if dest == nil && urls.contains(where: { $0.pathExtension.lowercased() == "zip" }) {
            unassigned = urls
            sheet = .assign
            return
        }
        do {
            try queue.add(urls, to: dest ?? .vault)
            results = []; older = []
            refresh()
        } catch { issue = error.localizedDescription }
    }

    func assign(_ name: String) {
        let urls = unassigned
        sheet = nil
        unassigned = []
        receive(urls, at: .google(name))
    }

    func prepare() {
        guard canStart else { return }
        refresh()
        guard let target, let drive else { issue = "保存先のドライブを選択して接続してください。"; return }
        do {
            let batch = try Batch(queue, root: drive, encryptVault: encryptVault, checkRoot: target.check)
            if !batch.needsPassword { start(batch, password: nil); return }
            if remembered, let secret = try credentials().read() {
                start(batch, password: secret)
            } else {
                remembered = false
                pending = batch
                sheet = .password
            }
        } catch { issue = error.localizedDescription }
    }

    func abandonPrompt() { pending = nil; sheet = nil }

    func setPassword(_ password: String) throws {
        try credentials().save(password, replace: remembered)
        remembered = true
    }

    func submit(_ password: String, remember: Bool) throws {
        guard let pending else { return }
        if remember { try setPassword(password) }
        abandonPrompt()
        start(pending, password: password)
    }

    func stop() {
        stopping = true
        current?.cancel()
    }

    func clear() {
        results = []
        older = []
        queue = Queue()
        encryptVault = true
        savedSources = []
    }

    func reveal(_ generations: [Generation]) {
        guard let root = target?.connected() else { issue = "登録したドライブを接続してください。"; return }
        NSWorkspace.shared.activateFileViewerSelecting(generations.map { $0.url(root) })
    }

    func trash(_ g: Generation) {
        do {
            guard let root = target?.connected() else { throw Problem("登録したドライブを接続してください。") }
            guard older.contains(g), history.older(in: [g.group], on: root, excluding: savedSources).contains(g)
            else { throw Problem("保存内容が変わったため削除を中止しました。") }
            try fm.trashItem(at: g.url(root), resultingItemURL: nil)
            history.entries.removeAll { $0.id == g.id }
            older.removeAll { $0.id == g.id }
            refresh()
        } catch { issue = "ゴミ箱に移動できませんでした。\n" + error.localizedDescription }
    }

    private func start(_ batch: Batch, password: String?) {
        stopping = false
        results = []
        older = []
        savedSources = batch.queue.items.map(\.url)
        status = RunStatus(file: "", label: "準備中", fraction: 0)
        let activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled], reason: "Drop Backup")
        let groups = batch.queue.destinations
        let reporter = Reporter(groups.flatMap(batch.queue.files), total: batch.queue.total) { [weak self] status in
            DispatchQueue.main.async {
                guard let self, self.busy, !self.stopping else { return }
                self.status = status
            }
        }
        let transfer = Transfer(update: reporter.report)
        transfer.begin = reporter.begin
        current = transfer
        Task {
            defer {
                current = nil
                status = nil
                stopping = false
                ProcessInfo.processInfo.endActivity(activity)
                refresh()
            }
            do {
                try batch.checkRoot(batch.root)
                try batch.checkCapacity(SSD.free(batch.root))
                for group in groups {
                    try transfer.check()
                    let g = try await Task.detached(priority: .userInitiated) {
                        try batch.save(group, password: password, transfer: transfer)
                    }.value
                    history.record(g)
                    results.append(g)
                    queue.items.removeAll { $0.destination == group }
                }
                encryptVault = true
                older = history.older(in: results.map(\.group), on: batch.root, excluding: savedSources)
            } catch {
                let message = error is CancellationError ? "保存を中止しました。" : error.localizedDescription
                let completed = results.map(\.group).joined(separator: "、")
                issue = message + (completed.isEmpty ? "" : "\n保存済み　\(completed)\n残りのファイルを再試行できます。")
                results = []
            }
        }
    }
}
