import SwiftUI
import AppKit

let accent = Color(red: 0.16, green: 0.38, blue: 0.90)

struct DropArea: NSViewRepresentable {
    let onDrop: ([URL]) -> Void
    let hover: (Bool) -> Void
    let browse: () -> Void

    final class Receiver: NSView {
        var area: DropArea?
        override init(frame: NSRect) {
            super.init(frame: frame)
            registerForDraggedTypes([.fileURL])
        }
        required init?(coder: NSCoder) { nil }
        override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
            area?.hover(true)
            return .copy
        }
        override func draggingExited(_ sender: NSDraggingInfo?) { area?.hover(false) }
        override func draggingEnded(_ sender: NSDraggingInfo) { area?.hover(false) }
        static func fileURLs(_ board: NSPasteboard) -> [URL]? {
            board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]
        }
        override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
            area?.hover(false)
            guard let urls = Self.fileURLs(sender.draggingPasteboard), !urls.isEmpty else { return false }
            DispatchQueue.main.async { self.area?.onDrop(urls) }
            return true
        }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) {
            let browse = area?.browse
            DispatchQueue.main.async { browse?() }
        }
    }
    func makeNSView(context: Context) -> Receiver { Receiver(frame: .zero) }
    func updateNSView(_ nsView: Receiver, context: Context) { nsView.area = self }
}

private let secondary = Color(nsColor: .secondaryLabelColor)

struct Home: View {
    @ObservedObject var model: Model
    @State private var confirmPlain = false
    @State private var trash: Generation?
    @State private var selection: URL?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: 0) {
            header
            if let status = model.status {
                working(status)
            } else if model.results.isEmpty {
                editor
                footer
            } else {
                finished
            }
        }
        .frame(minWidth: 485, idealWidth: 534, maxWidth: .infinity, minHeight: 460, idealHeight: 590, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
        .tint(accent)
        .onChange(of: model.queue.items.map(\.url)) { _, _ in selection = nil }
        .sheet(item: $model.sheet) { page in
            switch page {
            case .password: PasswordPanel(model: model)
            case .options: Options(model: model)
            case .add, .assign: FolderPanel(model: model, assigning: page == .assign)
            }
        }
        .alert("Drop Backup", isPresented: Binding(get: { model.issue != nil }, set: { if !$0 { model.issue = nil } })) {
            Button("OK") { model.issue = nil }
        } message: { Text(model.issue ?? "") }
        .alert("1Passwordを暗号化せずに保存しますか？", isPresented: $confirmPlain) {
            Button("キャンセル", role: .cancel) {}
            Button("暗号化せず保存", role: .destructive) { model.prepare() }
        } message: { Text("SSDを読める人は誰でもパスワードを閲覧できます。") }
        .alert("古いバックアップをゴミ箱に移動しますか？", isPresented: Binding(get: { trash != nil }, set: { if !$0 { trash = nil } }), presenting: trash) { entry in
            Button("キャンセル", role: .cancel) {}
            Button("ゴミ箱に移動", role: .destructive) { model.trash(entry) }
        } message: { entry in
            Text("\(entry.id)\n\(entry.stamps.count)件 ・ \(quantity(entry.size))\nこの世代だけが対象です。")
        }
    }

    private var header: some View {
        HStack(spacing: 9) {
            Image(systemName: "externaldrive.fill").font(.system(size: 18)).foregroundStyle(.secondary)
            Menu {
                if model.choices.isEmpty {
                    Text("書き込み可能な外付けドライブがありません")
                }
                ForEach(model.choices) { disk in
                    Button {
                        model.chooseDrive(disk)
                    } label: {
                        let sameName = model.choices.filter { $0.name == disk.name }.count > 1
                        let title = sameName ? disk.name + " (" + String(disk.id.suffix(6)) + ")" : disk.name
                        if disk.id == model.target?.id { Label(title,systemImage:"checkmark") }
                        else { Text(title) }
                    }
                }
                Divider()
                Button("再読み込み") { model.refresh() }
            } label: {
                Text(model.target?.name ?? "ドライブを選択")
                    .font(.system(size: 14, weight: .semibold, design: .rounded)).lineLimit(1)
            }.menuStyle(.borderlessButton).fixedSize().frame(maxWidth: 245, alignment: .leading)
                .disabled(model.busy || !model.results.isEmpty).help("保存先の外付けドライブを選択")
            Circle().fill(model.drive == nil ? Color.orange : Color.green).frame(width: 7,height: 7)
            Text(model.target == nil ? "未選択" : model.drive == nil ? "未接続" : model.capacity).font(.callout).foregroundStyle(.secondary)
            Spacer()
            Button { model.sheet = .options } label: {
                Image(systemName: "slider.horizontal.3").font(.system(size: 16, weight: .medium))
                    .frame(width: 26,height: 28).contentShape(Rectangle())
            }.buttonStyle(.plain).help("保存設定").accessibilityLabel("保存設定").disabled(model.busy)
        }.padding(.horizontal, 21).padding(.top, 2).padding(.bottom, 9)
    }

    private var editor: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 9) {
                    HStack {
                        Text("Google Takeout").font(.system(size: 15,weight: .semibold))
                        Spacer()
                        Text("ZIPをそのまま保存").font(.callout).foregroundStyle(.secondary)
                    }
                    ForEach(model.names, id: \.self) { name in
                        TargetCard(model: model, destination: .google(name), selection: $selection).id(name)
                    }
                    HStack {
                        Button { model.sheet = .add } label: { Label("保存先を追加", systemImage: "plus") }.buttonStyle(.link)
                        Spacer()
                        Text("同じ枠のZIPはまとめて1世代").font(.callout).foregroundStyle(.secondary)
                    }
                    HStack {
                        Text("1Password").font(.system(size: 15,weight: .semibold))
                        Spacer()
                        Toggle(model.encryptVault ? "暗号化オン" : "暗号化オフ", isOn: $model.encryptVault).toggleStyle(.switch).controlSize(.small)
                    }.padding(.top, 10)
                    TargetCard(model: model, destination: .vault, selection: $selection)
                    if !model.encryptVault {
                        Label("パスワードを含むデータが暗号化されずに保存されます。", systemImage: "exclamationmark.triangle.fill")
                            .font(.callout).foregroundStyle(.red)
                    } else {
                        Label(model.remembered ? "AES-256 ・ キーチェーンのパスワードを使用" : "AES-256 ・ 保存時にZIPのパスワードを入力", systemImage: "lock.fill")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                }.padding(.horizontal, 21).padding(.top, 6).padding(.bottom, 14)
            }
            .onChange(of: model.names) { old, new in
                if new.count > old.count, let added = new.last { withAnimation { proxy.scrollTo(added) } }
            }
        }
    }

    private var footer: some View {
        VStack(spacing: 9) {
            Divider()
            if let free = model.free, let size = model.diskSize, size > 0 {
                HStack {
                    Text("空き " + quantity(free))
                    Spacer()
                    if model.enough {
                        Text("保存後の空き 約" + quantity(free - model.queue.total)).foregroundStyle(scheme == .dark ? Color.cyan : accent)
                    } else {
                        Text(quantity(model.queue.required - free) + " 不足 ・ 自動削除はしません").foregroundStyle(.red)
                    }
                }.font(.callout).monospacedDigit()
                GeometryReader { geo in
                    HStack(spacing: 0) {
                        Rectangle().fill(secondary.opacity(0.48)).frame(width: geo.size.width * min(1,max(0,1-Double(free)/Double(size))))
                        Rectangle().fill(model.enough ? accent : .red).frame(width: geo.size.width * min(Double(free), Double(model.queue.total))/Double(size))
                        Spacer(minLength: 0)
                    }.background(secondary.opacity(0.12)).clipShape(Capsule())
                }.frame(height: 7)
            } else {
                Label(model.target == nil ? "上のメニューから保存先の外付けドライブを選んでください。" : model.drive == nil ? "登録したドライブを接続してください。" : "SSDの空き容量を確認できません。", systemImage: "externaldrive.badge.exclamationmark").font(.callout).foregroundStyle(.secondary)
            }
            HStack {
                Text(selection != nil ? "移動先の枠をクリック" : model.queue.items.isEmpty ? "ファイルをドロップ、または枠をクリック" :
                    "\(model.queue.items.count)件 ・ \(quantity(model.queue.total))")
                    .font(.callout).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.85)
                Spacer()
                Button("クリア") { model.clear(); selection = nil }.disabled(model.queue.items.isEmpty)
                Button("まとめて保存") {
                    selection = nil
                    if !model.encryptVault && !model.queue.files(.vault).isEmpty { confirmPlain = true }
                    else { model.prepare() }
                }.keyboardShortcut(.return,modifiers: [.command])
                    .buttonStyle(.borderedProminent).controlSize(.large)
                    .disabled(model.queue.items.isEmpty || !model.enough || model.drive == nil || selection != nil)
            }.padding(.top, 4)
        }.padding(.horizontal,21).padding(.bottom,16)
    }

    private func working(_ status: RunStatus) -> some View {
        VStack(spacing: 15) {
            Spacer()
            Image(systemName: status.label.contains("照合") ? "checkmark.shield.fill" : "externaldrive.fill")
                .font(.system(size: 42)).foregroundStyle(accent.gradient)
            Text(status.file).font(.headline).lineLimit(1).truncationMode(.middle)
            ProgressView(value: min(1, status.fraction))
            HStack {
                Text(model.stopping ? "中止しています…" : status.label).lineLimit(1)
                Spacer()
                Text(status.fraction,format: .percent.precision(.fractionLength(0))).monospacedDigit()
            }.font(.callout).foregroundStyle(.secondary)
            Button("中止", action: model.stop).disabled(model.stopping)
            Spacer()
        }.padding(.horizontal,45)
    }

    private var finished: some View {
        VStack(spacing: 12) {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 45)).foregroundStyle(.green)
            Text("保存と照合が完了しました").font(.title2.bold())
            Text("元ファイルはそのまま残っています。").foregroundStyle(.secondary)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(model.results) { entry in
                        HStack {
                            Label(entry.id,systemImage: entry.folder ? "folder" : "doc")
                                .truncationMode(.middle).lineLimit(1).help(entry.id)
                            Spacer()
                            Text("\(entry.stamps.count)件 ・ \(quantity(entry.size))").foregroundStyle(.secondary)
                        }.font(.callout)
                    }
                    if !model.older.isEmpty {
                        Divider()
                        Text("最新3世代より古いバックアップ").font(.headline)
                        Text("残しておくこともできます。").font(.callout).foregroundStyle(.secondary)
                        ForEach(model.older) { entry in
                            HStack {
                                Button(entry.id) { model.reveal([entry]) }.buttonStyle(.link).lineLimit(1).truncationMode(.middle)
                                Spacer()
                                Text(quantity(entry.size)).foregroundStyle(.secondary)
                                Button("削除を確認…") { trash = entry }
                            }.font(.callout)
                        }
                    }
                }.padding(15).background(.background,in: RoundedRectangle(cornerRadius: 13))
            }
            HStack {
                Button("Finderで表示") { model.reveal(model.results) }
                Spacer()
                Button(model.older.isEmpty ? "完了" : "削除せず完了") { model.clear() }
                    .buttonStyle(.borderedProminent).controlSize(.large)
            }
        }.padding(.horizontal,22).padding(.vertical,18)
    }
}

struct TargetCard: View {
    @ObservedObject var model: Model
    let destination: Destination
    @Binding var selection: URL?
    @State private var hover = false
    var vault: Bool { destination == .vault }
    var files: [Input] { model.queue.files(destination) }

    func activate() {
        if let url = selection, !vault {
            selection = nil
            model.receive([url], at: destination)
        } else { model.browse(destination) }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 13,style: .continuous)
        let highlight = hover || (selection != nil && !vault)
        VStack(spacing: 0) {
            HStack(spacing: 11) {
                Image(systemName: vault ? (model.encryptVault ? "lock.shield.fill" : "lock.open.fill") : "folder.fill")
                    .font(.system(size: 24)).foregroundStyle((vault ? Color.indigo : .blue).gradient).frame(width: 30)
                VStack(alignment: .leading,spacing: 3) {
                    Text(vault ? "保管庫の書き出し" : destination.label)
                        .font(.system(size: 14,weight: .semibold)).lineLimit(1)
                    Text(destination.preview(day: Batch.today(), encrypted: model.encryptVault,count: files.count))
                        .font(.system(size: 11.5)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
                Spacer(minLength: 2)
                Label(highlight ? "ここに追加" : (!files.isEmpty ? "追加" : (vault ? ".1pux をドロップ" : "ZIP をドロップ")),
                      systemImage: "tray.and.arrow.down")
                    .font(.callout).foregroundStyle(.blue).fixedSize()
            }
            .padding(.horizontal,14).frame(height: 59).contentShape(Rectangle())
            .overlay {
                DropArea(onDrop: { urls in selection = nil; model.receive(urls, at: destination) },
                         hover: { hover = $0 }, browse: activate)
            }
            .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton).accessibilityAction { activate() }
            ForEach(files) { item in
                Divider().padding(.horizontal,10)
                HStack(spacing: 8) {
                    Image(systemName: "doc.zipper").foregroundStyle(.secondary)
                    if vault {
                        Text(item.url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                    } else {
                        Button(item.url.lastPathComponent) { selection = selection == item.url ? nil : item.url }
                            .buttonStyle(.plain).lineLimit(1).truncationMode(.middle)
                            .foregroundStyle(selection == item.url ? Color.blue : Color.primary)
                            .onDrag { NSItemProvider(object: item.url as NSURL) }
                            .help("別の保存先へドラッグするか、クリックしてから移動先の枠をクリック")
                    }
                    Spacer(minLength: 3)
                    Text(quantity(item.size)).foregroundStyle(.secondary)
                    Button {
                        if selection == item.url { selection = nil }
                        model.queue.items.removeAll { $0.url == item.url }
                    } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                        .buttonStyle(.plain).help("保存対象から外す")
                }.padding(.horizontal,14).frame(height: 28).font(.callout)
            }
        }
        .background(shape.fill(highlight ? accent.opacity(0.11) : Color(nsColor: .controlBackgroundColor).opacity(0.7)))
        .overlay(shape.strokeBorder(highlight ? accent : secondary.opacity(0.42),
                                    style: StrokeStyle(lineWidth: highlight ? 2 : 1.2,dash: files.isEmpty ? [5,4] : []))
            .allowsHitTesting(false))
        .animation(.easeOut(duration: 0.12), value: hover)
    }
}
