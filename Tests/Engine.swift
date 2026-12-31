import Foundation

func expectFailure(_ work: () throws -> Void) {
    do { try work(); fatalError("Expected failure") } catch {}
}
func require(_ cond: Bool, line: Int = #line) { if !cond { fatalError("Failed at line \(line)") } }

@main struct Test {
    static func main() throws {
        let scratch = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: scratch, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: scratch) }
        let external = CommandLine.arguments.contains("--exfat")
        let parent = external ? URL(fileURLWithPath: fm.currentDirectoryPath).appendingPathComponent(".build/TestMount") : scratch
        if external { require(try parent.resourceValues(forKeys: [.volumeNameKey]).volumeName == "DropTest") }
        let root = parent.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) }
        let a = scratch.appendingPathComponent("takeout-001.zip")
        let b = scratch.appendingPathComponent("takeout-002.zip")
        let vault = scratch.appendingPathComponent("ダミー.1pux")
        let fake = Data([80,75,3,4]) + Data(repeating: 0x22, count: 2 * 1024 * 1024)
        for f in [a,b,vault] { try fake.write(to: f) }
        let pw = "dummy-test-only-passphrase"
        let t = Transfer { _,_ in }
        let home = Destination.google("個人用")
        let office = Destination.google("仕事用")
        var q = Queue()
        try q.add([a,b,vault,a], to: home)
        require(q.files(home).count == 2 && q.files(.vault).count == 1)
        try q.add([b], to: office)
        require(q.files(home).count == 1 && q.files(office).count == 1)
        try q.add([b], to: home)
        expectFailure { try q.add([a], to: .vault) }
        require(!Destination.validName("../escape") && !Destination.validName(".."))
        expectFailure { _ = try Batch(q, root: root, encryptVault: true, checkRoot: SSD(id:UUID().uuidString, name:"Test").check) }
        let batch = try Batch(q, root: root, encryptVault: true, checkRoot: { _ in })
        expectFailure { try batch.checkCapacity(100) }
        expectFailure { _ = try batch.save(.vault, password: nil, transfer: t) }
        let result = try batch.save(.vault, password: pw, transfer: t)
        let output = result.url(root)
        require(result.unchanged(on: root))
        require(result.id == "1Password/\(batch.day).zip")
        require(try Data(contentsOf: output) != fake)
        expectFailure { try t.verify(vault, target: output, password: "wrong", size: Int64(fake.count)) }
        let proc = Process()
        let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
        let binaries = path.split(separator:":").flatMap { dir in ["7zz","7z"].map { String(dir) + "/" + $0 } }
        guard let binary = binaries.first(where: fm.isExecutableFile) else { throw Problem("Install 7-Zip to run the compatibility test.") }
        proc.executableURL = URL(fileURLWithPath: binary)
        proc.arguments = ["t","-p" + pw,output.path]
        try proc.run()
        proc.waitUntilExit()
        require(proc.terminationStatus == 0)
        let plain = try Batch(q, root: root, encryptVault: false, checkRoot: { _ in })
        let plainResult = try plain.save(.vault, password: nil, transfer: t)
        require(try Data(contentsOf: plainResult.url(root)) == fake)
        require(plainResult.name.hasSuffix(".1pux"))
        let change = try FileHandle(forWritingTo: output)
        try change.seek(toOffset: 1024)
        try change.write(contentsOf: Data([1,2,3]))
        try change.close()
        expectFailure { try t.verify(vault, target: output, password: pw, size: Int64(fake.count)) }
        var history = History()
        var oldest: Generation!
        for i in 1...4 {
            let g = try batch.save(home, password: pw, transfer: t)
            require(g.stamps.count == 2 && g.unchanged(on: root))
            if i == 1 { oldest = g }
            if i > 1 { require(g.name.hasSuffix("(\(i))")) }
            require(try Data(contentsOf: g.url(root).appendingPathComponent(a.lastPathComponent)) == fake)
            history.record(g)
            require(history.older(in: [home.id], on: root).count == (i == 4 ? 1 : 0))
        }
        require(history.older(in: [home.id], on: root, excluding: [oldest.url(root).appendingPathComponent(a.lastPathComponent)]).isEmpty)
        require(history.older(in: [office.id], on: root).isEmpty)
        try fake.write(to: oldest.url(root).appendingPathComponent("other"))
        require(history.older(in: [home.id], on: root).isEmpty)
        let cancel = Transfer { _, _ in }
        cancel.begin = { [weak cancel] item in if item.url == b { cancel?.cancel() } }
        expectFailure { _ = try batch.save(home, password: pw, transfer: cancel) }
        require(try fm.contentsOfDirectory(atPath: root.appendingPathComponent(home.id).path).count == 4)
        require(try Data(contentsOf: vault) == fake)
        try Data("changed input".utf8).write(to: a)
        expectFailure { _ = try batch.save(home, password: pw, transfer: t) }
        expectFailure { _ = try Input(a, destination: home) }
        print("PASS: mixed drop, reassignment, disk check, capacity, 7-Zip, plaintext, generations, no overwrite, cancellation, changed and corrupt data")
        if CommandLine.arguments.contains("--zip64") {
            try fake.write(to: a)
            let h = try FileHandle(forWritingTo: a)
            try h.truncate(atOffset: 4_294_967_296 + 99)
            try h.close()
            var big = Queue()
            try big.add([a], to: home)
            let huge = try Batch(big, root: root, encryptVault: true, checkRoot: { _ in })
            let copy = try huge.save(home, password: nil, transfer: t)
            require(copy.size == 4_294_967_395)
            print("PASS: streaming copy and verification over 4 GiB")
        }
    }
}
