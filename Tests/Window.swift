import AppKit
import SwiftUI

@main @MainActor struct Preview {
    static func main() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let suite = "Drop.Backup.Test." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName:suite) }
        let model = Model(defaults: defaults)
        model.drive = URL(fileURLWithPath: "/Volumes/Sample SSD")
        model.free = 166_200_000_000
        model.diskSize = 480_000_000_000
        func shot<V: View>(_ view: V, name: String, size: CGSize?, dark: Bool = false) throws {
            let host = NSHostingView(rootView: view.background(Color(nsColor: .windowBackgroundColor)))
            let frame = NSRect(origin:.zero,size: size ?? host.fittingSize)
            let window = NSWindow(contentRect: frame,styleMask:[.borderless],backing:.buffered,defer:false)
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            window.contentView = host
            window.setContentSize(frame.size)
            window.setFrameOrigin(NSPoint(x:-12000,y:-12000))
            window.orderBack(nil)
            RunLoop.main.run(until: Date().addingTimeInterval(0.2))
            host.layoutSubtreeIfNeeded()
            host.displayIfNeeded()
            let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
            host.cacheDisplay(in: host.bounds,to: rep)
            let path = URL(fileURLWithPath: ".build/\(name).png")
            try rep.representation(using:.png,properties:[:])!.write(to:path)
            print("Rendered",name,host.bounds.size)
            window.orderOut(nil)
        }
        let size = NSSize(width:534,height:590)
        try shot(Home(model:model),name:"empty",size:size)
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at:dir,withIntermediateDirectories:false)
        defer { try? fm.removeItem(at:dir) }
        for (name,folder) in [("takeout-20261231-001.zip","個人用"),("takeout-20261231-002.zip","個人用"),("work.zip","仕事用"),("vault.1pux","仕事用")] {
            let url = dir.appendingPathComponent(name)
            try (Data([80,75,3,4])+Data(repeating:1,count:8192)).write(to:url)
            try model.queue.add([url],to:.google(folder))
        }
        try shot(Home(model:model),name:"filled",size:size,dark:true)
        try shot(PasswordPanel(model:model),name:"passpanel",size:nil)
        try shot(Options(model:model),name:"options",size:nil)
        model.free = 1
        precondition(!model.enough)
        model.clear()
        try model.addFolder("追加テスト")
        precondition(Model(defaults:defaults).names.contains("追加テスト"))
    }
}
