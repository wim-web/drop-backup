import AppKit
import SwiftUI

@main @MainActor struct Integration {
    static func main() async throws {
        let root = try checkedDisk()
        let suite = "Drop.Backup.Integration." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName:suite) }
        let target = SSD.external(at: root)!
        let first = Model(defaults:defaults)
        first.refresh()
        precondition(first.target == nil && first.drive == nil)
        first.chooseDrive(target)
        precondition(first.target == target && first.drive?.path == root.path)
        let wrong = SSD(id: UUID().uuidString, name: target.name)
        precondition(wrong.connected() == nil)
        first.chooseDrive(wrong)
        precondition(first.target == target && first.issue != nil)
        let scratch = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at:scratch,withIntermediateDirectories:false)
        defer { try? fm.removeItem(at:scratch) }
        let a = scratch.appendingPathComponent("takeout-001.zip")
        let b = scratch.appendingPathComponent("takeout-002.zip")
        let c = scratch.appendingPathComponent("takeout-2026.zip")
        let vault = scratch.appendingPathComponent("test.1pux")
        let data = Data([80,75,3,4]) + Data(repeating: 5,count:100_000)
        for u in [a,b,c,vault] { try data.write(to:u) }
        let pb = NSPasteboard.withUniqueName()
        defer { pb.releaseGlobally() }
        precondition(pb.writeObjects([a as NSURL,b as NSURL,vault as NSURL]))
        let drop = DropArea.Receiver.fileURLs(pb)!
        precondition(drop.count == 3)
        let home = Destination.google(UUID().uuidString)
        let work = Destination.google(UUID().uuidString)
        defaults.set(target.id, forKey: "originalDriveID")
        defaults.set(true, forKey: "remembered")
        precondition(Model(defaults:defaults).remembered)
        defaults.set(false, forKey: "remembered")
        for run in 1...4 {
            let model = Model(defaults:defaults)
            model.receive(drop,at:home)
            model.receive([c],at:work)
            precondition(model.drive?.path == root.path && model.queue.items.count == 4)
            precondition(model.queue.files(.vault).count == 1)
            model.prepare()
            precondition(model.sheet == .password)
            try model.submit("dummy-password-test",remember:false)
            while model.busy { try await Task.sleep(nanoseconds: 10_000_000) }
            if let issue = model.issue { throw Problem(issue) }
            precondition(model.results.count == 3 && model.queue.items.isEmpty)
            precondition(model.results.allSatisfy { $0.unchanged(on:root) })
            if run == 4 {
                precondition(model.older.count == 3)
                precondition(Set(model.older.map(\.group)) == Set([home.id,work.id,Destination.vault.id]))
                for g in model.older { precondition(fm.fileExists(atPath:g.url(root).path)) }
                print("PASS: pasteboard file URLs, onboarding, routing, save, history across launches, 3 independent confirmations, no auto-delete")
            } else { precondition(model.older.isEmpty) }
        }
    }

    static func checkedDisk() throws -> URL {
        let root = URL(fileURLWithPath:fm.currentDirectoryPath).appendingPathComponent(".build/TestMount",isDirectory:true)
        guard root.path.hasSuffix("/.build/TestMount"), SSD.external(at: root) != nil,
              try root.resourceValues(forKeys:[.volumeNameKey]).volumeName == "DropTest" else {
            throw Problem("Missing temporary test disk")
        }
        return root
    }
}
