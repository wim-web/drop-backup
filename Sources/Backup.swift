import Foundation

let fm = FileManager.default
func quantity(_ bytes: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: bytes, countStyle: .decimal)
}

struct SSD: Identifiable, Equatable {
    let id: String
    let name: String

    static func external(at root: URL) -> SSD? {
        let keys: Set<URLResourceKey> = [.volumeUUIDStringKey, .volumeIsLocalKey,
            .volumeIsReadOnlyKey, .volumeIsInternalKey, .volumeNameKey, .volumeURLKey]
        guard let info = try? root.resourceValues(forKeys: keys),
              root.path != "/", info.volumeIsLocal == true, info.volumeIsInternal != true,
              info.volumeIsReadOnly == false,
              info.volume?.standardizedFileURL.path == root.standardizedFileURL.path,
              let id = info.volumeUUIDString, !id.isEmpty else { return nil }
        return SSD(id: id.uppercased(), name: info.volumeName ?? root.lastPathComponent)
    }

    static func choices() -> [SSD] {
        let urls = fm.mountedVolumeURLs(includingResourceValuesForKeys: nil, options: [.skipHiddenVolumes]) ?? []
        return urls.compactMap(external).sorted { $0.name < $1.name }
    }

    func connected() -> URL? {
        let volumes = fm.mountedVolumeURLs(includingResourceValuesForKeys: [.volumeUUIDStringKey], options: []) ?? []
        let matches = volumes.filter {
            (try? $0.resourceValues(forKeys: [.volumeUUIDStringKey]).volumeUUIDString?.uppercased()) == id
        }
        guard matches.count == 1, let root = matches.first, Self.external(at: root)?.id == id else { return nil }
        return root
    }

    static func free(_ root: URL) -> Int64? {
        (try? fm.attributesOfFileSystem(forPath: root.path)[.systemFreeSize] as? NSNumber)?.int64Value
    }

    func check(_ root: URL) throws {
        guard connected()?.standardizedFileURL.path == root.standardizedFileURL.path else {
            throw Problem("登録したドライブが見つかりません。接続と書き込み権限を確認してください。")
        }
    }
}

enum Destination: Hashable, Identifiable {
    case google(String), vault
    var id: String { components.joined(separator: "/") }
    var components: [String] {
        switch self {
        case .google(let name): return ["Google", name]
        case .vault: return ["1Password"]
        }
    }
    var label: String { components.last! }
    static func validName(_ value: String) -> Bool {
        let forbidden = CharacterSet(charactersIn: "/\\:*?\"<>|").union(.controlCharacters)
        return !value.isEmpty && value.utf16.count <= 80 && !value.hasPrefix(".") && !value.hasSuffix(".")
            && value == value.trimmingCharacters(in: .whitespacesAndNewlines)
            && value.rangeOfCharacter(from: forbidden) == nil
    }
    func preview(day: String, encrypted: Bool, count: Int) -> String {
        let suffix = self == .vault && count <= 1 ? (encrypted ? ".zip" : ".1pux") : ""
        return id + "/" + day + suffix
    }
}

struct Input: Identifiable {
    let url: URL
    let size: Int64
    let modified: Date
    var destination: Destination
    var id: URL { url }
    var isVault: Bool { url.pathExtension.lowercased() == "1pux" }

    init(_ source: URL, destination: Destination) throws {
        let file = URL(fileURLWithPath: source.standardizedFileURL.path)
        let ext = file.pathExtension.lowercased()
        guard source.isFileURL, ["1pux", "zip"].contains(ext) else {
            throw Problem("Google Takeout のZIPか、1Passwordの .1pux を選んでください。")
        }
        if ext == "zip" && destination == .vault { throw Problem("ZIPはGoogleの保存先にドロップしてください。") }
        let props = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey, .contentModificationDateKey])
        guard props.isRegularFile == true, props.isSymbolicLink != true,
              let bytes = props.fileSize, bytes > 0, let date = props.contentModificationDate else {
            throw Problem("通常のファイルを指定してください。")
        }
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        guard let signature = try handle.read(upToCount: 4), signature == Data([80,75,3,4]) ||
              signature == Data([80,75,5,6]) else {
            throw Problem("ZIP形式を確認できません。ダウンロードの完了を確認してください。")
        }
        self.url = file
        self.size = Int64(bytes)
        self.modified = date
        self.destination = ext == "1pux" ? .vault : destination
    }

    func confirmUnchanged() throws {
        let props = try URL(fileURLWithPath: url.path).resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey, .isSymbolicLinkKey])
        guard props.fileSize == Int(size), props.contentModificationDate == modified, props.isSymbolicLink != true else {
            throw Problem("元ファイルが変更されました。再度追加してください。")
        }
    }
}

struct Queue {
    var items: [Input] = []
    var total: Int64 { items.reduce(0) { $0 + $1.size } }
    var required: Int64 { items.isEmpty ? 0 : total + Int64(items.count + 1) * 1024 * 1024 }
    var destinations: [Destination] {
        var seen = Set<Destination>()
        return items.map(\.destination).filter { seen.insert($0).inserted }
    }
    func files(_ d: Destination) -> [Input] { items.filter { $0.destination == d } }

    mutating func add(_ urls: [URL], to dest: Destination) throws {
        var pending = items
        for url in urls {
            let file = try Input(url, destination: dest)
            pending.removeAll { $0.url == file.url }
            if pending.contains(where: {
                $0.destination == file.destination &&
                $0.url.lastPathComponent.caseInsensitiveCompare(file.url.lastPathComponent) == .orderedSame
            }) {
                throw Problem("同じ保存先に同名のファイルがあります。別の保存先を選んでください。")
            }
            pending.append(file)
        }
        items = pending
    }
}

struct Generation: Codable, Identifiable, Equatable {
    struct Stamp: Codable, Equatable {
        let name: String
        let size: Int64
        let modified: Int64
        init(_ url: URL) throws {
            let props = try url.resourceValues(forKeys: [.fileSizeKey,.contentModificationDateKey,.isRegularFileKey,.isSymbolicLinkKey])
            guard let bytes = props.fileSize, let time = props.contentModificationDate,
                  props.isRegularFile == true, props.isSymbolicLink != true else { throw Problem("保存内容が変わっています。") }
            name = url.lastPathComponent
            size = Int64(bytes)
            modified = Int64(time.timeIntervalSince1970)
        }
    }
    let group: String
    let name: String
    let folder: Bool
    let stamps: [Stamp]
    var id: String { group + "/" + name }
    var size: Int64 { stamps.reduce(0) { $0 + $1.size } }
    func url(_ root: URL) -> URL { root.appendingPathComponent(id, isDirectory: folder) }

    func unchanged(on root: URL) -> Bool {
        let parts = group.components(separatedBy: "/")
        guard (group == "1Password" || (parts.count == 2 && parts[0] == "Google")),
              (parts + [name]).allSatisfy(Destination.validName), !stamps.isEmpty else { return false }
        do {
            var path = root
            let volume = try root.resourceValues(forKeys: [.volumeUUIDStringKey]).volumeUUIDString
            for part in parts + [name] {
                path.appendPathComponent(part)
                let v = try path.resourceValues(forKeys: [.volumeUUIDStringKey, .isSymbolicLinkKey, .isDirectoryKey])
                guard v.isSymbolicLink == false, v.volumeUUIDString == volume else { return false }
            }
            let files = folder ? try fm.contentsOfDirectory(at: path, includingPropertiesForKeys: nil) : [path]
            let actual = try files.map(Stamp.init).sorted { $0.name < $1.name }
            return actual == stamps
        } catch { return false }
    }
}

struct History: Codable {
    // Keep a private index on this Mac. A directory found on the disk by name alone is never a deletion candidate.
    var entries: [Generation] = []
    mutating func record(_ g: Generation) {
        entries.removeAll { $0.id == g.id }
        entries.append(g)
    }

    func older(in groups: [String], on root: URL, excluding sources: [URL] = []) -> [Generation] {
        groups.flatMap { key -> [Generation] in
            let intact = entries.filter { $0.group == key && $0.unchanged(on: root) }
            return intact.dropLast(3).filter { entry in
                let path = entry.url(root).resolvingSymlinksInPath().path.lowercased()
                return !sources.contains {
                    let source = $0.resolvingSymlinksInPath().path.lowercased()
                    return source == path || source.hasPrefix(path + "/")
                }
            }
        }
    }
}

struct Batch {
    let queue: Queue
    let root: URL
    let day: String
    let encryptVault: Bool
    let checkRoot: (URL) throws -> Void
    var needsPassword: Bool { encryptVault && queue.destinations.contains(.vault) }
    static func today() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }
    init(_ queue: Queue, root: URL, encryptVault: Bool, checkRoot: @escaping (URL) throws -> Void) throws {
        guard !queue.items.isEmpty else { throw Problem("ファイルを追加してください。") }
        self.root = root
        self.checkRoot = checkRoot
        self.queue = queue
        self.day = Self.today()
        self.encryptVault = encryptVault
        try checkRoot(root)
        try checkCapacity(SSD.free(root))
        for item in queue.items {
            guard item.isVault == (item.destination == .vault),
                  item.destination.components.allSatisfy(Destination.validName) else {
                throw Problem("保存先の名前を確認してください。")
            }
            try item.confirmUnchanged()
        }
    }

    func checkCapacity(_ available: Int64?) throws {
        guard let available else { throw Problem("空き容量を確認できません。SSDへのアクセスを許可してください。") }
        if queue.required > available {
            throw Problem("SSDの空き容量が不足しています。必要な容量は約\(quantity(queue.required))、空きは\(quantity(available))です。")
        }
    }

    private func folder(for destination: Destination) throws -> URL {
        try checkRoot(root)
        var folder = root
        let volume = try root.resourceValues(forKeys: [.volumeUUIDStringKey]).volumeUUIDString
        for name in destination.components {
            guard Destination.validName(name) else { throw Problem("保存先が不正です。") }
            folder.appendPathComponent(name, isDirectory: true)
            if mkdir(folder.path, 0o700) != 0 && errno != EEXIST {
                if errno == EPERM || errno == EACCES {
                    throw Problem("SSDに書き込めません。システム設定の「プライバシーとセキュリティ」→「ファイルとフォルダ」でリムーバブルボリュームへのアクセスを許可してください。")
                }
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
            let info = try folder.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .volumeUUIDStringKey])
            guard info.isDirectory == true, info.isSymbolicLink == false,
                  info.volumeUUIDString == volume else { throw Problem("保存先が通常のフォルダではありません。") }
        }
        return folder
    }

    private func publish(_ staged: URL, in parent: URL, suffix: String) throws -> URL {
        for index in 1...10000 {
            let name = day + (index == 1 ? "" : " (\(index))") + suffix
            let dest = parent.appendingPathComponent(name, isDirectory: suffix.isEmpty)
            if renamex_np(staged.path, dest.path, UInt32(RENAME_EXCL)) == 0 { return dest }
            let code = errno
            if code == EEXIST || code == ENOTEMPTY { continue }
            if code == ENOTSUP || code == EINVAL {
                if fm.fileExists(atPath: dest.path) { continue }
                try fm.moveItem(at: staged, to: dest)
                return dest
            }
            throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
        }
        throw Problem("同名ファイルが多すぎます。")
    }

    // Publish a multi-part export only once all its parts have passed verification.
    func save(_ dest: Destination, password: String?, transfer: Transfer) throws -> Generation {
        let files = queue.files(dest)
        guard !files.isEmpty else { throw Problem("保存対象がありません。") }
        let encrypt = dest == .vault && encryptVault
        guard !encrypt || password?.isEmpty == false else { throw Problem("パスワードが必要です。") }
        try transfer.check()
        let parent = try folder(for: dest)
        let stage = parent.appendingPathComponent(".drop-backup-\(UUID().uuidString).partial", isDirectory: true)
        try fm.createDirectory(at: stage, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: stage) }
        let single = dest == .vault && files.count == 1
        let ext = encrypt ? ".zip" : ".1pux"
        var outputs: [URL] = []
        for (index, input) in files.enumerated() {
            try transfer.check()
            try input.confirmUnchanged()
            let name = encrypt ? "1Password-\(index + 1).zip" : input.url.lastPathComponent
            let temp = stage.appendingPathComponent(name)
            transfer.begin(input)
            if encrypt, let password {
                try transfer.encrypt(input.url, to: temp, entry: "1Password.1pux", password: password)
                let written = try FileHandle(forWritingTo: temp)
                try written.synchronize()
                try written.close()
            } else {
                try transfer.copy(input.url, to: temp, size: input.size)
            }
            try transfer.check()
            try input.confirmUnchanged()
            try transfer.verify(input.url, target: temp, password: encrypt ? password : nil, size: input.size)
            try input.confirmUnchanged()
            outputs.append(temp)
        }
        try transfer.check()
        try checkRoot(root)
        let final = try publish(single ? outputs[0] : stage, in: parent, suffix: single ? ext : "")
        let stamps = try outputs.map { try Generation.Stamp(single ? final : final.appendingPathComponent($0.lastPathComponent)) }
        return Generation(group: dest.id, name: final.lastPathComponent, folder: !single,
                          stamps: stamps.sorted { $0.name < $1.name })
    }
}
