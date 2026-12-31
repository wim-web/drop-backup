import AppKit
import SwiftUI

@main @MainActor
final class Delegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var window: NSWindow!
    private let model = Model()
    private var initial: [URL] = []

    static func main() {
        let app = NSApplication.shared
        let delegate = Delegate()
        app.setActivationPolicy(.regular)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let menu = NSMenu()
        let main = NSMenu()
        let edit = NSMenu(title: "編集")
        let file = NSMenu(title: "ファイル")
        for submenu in [main, file, edit] {
            let item = NSMenuItem()
            menu.addItem(item)
            item.submenu = submenu
        }
        main.addItem(withTitle: "Drop Backup について", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        main.addItem(withTitle: "設定…", action: #selector(settings), keyEquivalent: ",").target = self
        main.addItem(.separator())
        main.addItem(withTitle: "Drop Backup を隠す", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        main.addItem(withTitle: "Drop Backup を終了", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        file.addItem(withTitle: "ファイルを選択…", action: #selector(choose), keyEquivalent: "o").target = self
        file.addItem(withTitle: "閉じる", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        edit.addItem(withTitle: "コピー", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "ペースト", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "すべてを選択", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        NSApp.mainMenu = menu
        model.refresh()
        let content = NSHostingView(rootView: Home(model: model))
        window = NSWindow(contentRect: NSRect(origin: .zero, size: NSSize(width: 534, height: 590)),
                          styleMask: [.titled,.closable,.miniaturizable,.resizable], backing: .buffered, defer: false)
        window.title = "Drop Backup"
        window.titlebarAppearsTransparent = true
        window.contentView = content
        window.contentMinSize = NSSize(width: 485, height: 460)
        window.delegate = self
        window.isReleasedWhenClosed = false
        window.center()
        window.setFrameAutosaveName("DropBackupWindow")
        Timer.scheduledTimer(withTimeInterval: 12, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.window.isVisible, !self.model.busy, self.model.sheet == nil else { return }
                self.model.refresh()
            }
        }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        for event in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification, NSWorkspace.didRenameVolumeNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(reload), name: event, object: nil)
        }
        if !initial.isEmpty { model.receive(initial); initial = [] }
    }

    @objc func choose() { if model.canStart { model.browse() } }
    @objc func settings() { if model.canStart { model.sheet = .options } }
    @objc func reload() { model.refresh() }
    func applicationDidBecomeActive(_ notification: Notification) { model.refresh() }
    func application(_ application: NSApplication, open urls: [URL]) {
        if window == nil { initial.append(contentsOf: urls); return }
        window.makeKeyAndOrderFront(nil)
        model.receive(urls)
    }
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if model.busy { NSSound.beep(); return false }
        return true
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if model.busy { NSSound.beep(); return .terminateCancel }
        return .terminateNow
    }
}
