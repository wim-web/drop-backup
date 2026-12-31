import SwiftUI

struct FolderPanel: View {
    @ObservedObject var model: Model
    let assigning: Bool
    @State private var name = ""
    @State private var error = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Text(assigning ? "Googleの保存先を選択" : "Googleの保存先を追加").font(.title3.bold())
            if assigning {
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(model.names, id: \.self) { value in
                            Button { model.assign(value) } label: {
                                HStack { Label(value,systemImage: "folder"); Spacer(); Image(systemName:"chevron.right") }
                            }
                        }
                    }
                }.frame(height: min(130, CGFloat(model.names.count * 31)))
            }
            Text("SSD上でアカウントを区別するフォルダ名です。保存するまでは作成されません。")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            TextField("例　家族用", text:$name).textFieldStyle(.roundedBorder)
            if !error.isEmpty { Text(error).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button("キャンセル") { model.sheet = nil }.keyboardShortcut(.cancelAction)
                Button("追加") {
                    do {
                        try model.addFolder(name)
                        if assigning, let value = model.names.last { model.assign(value) }
                        else { model.sheet = nil }
                    } catch { self.error = error.localizedDescription }
                }.keyboardShortcut(.defaultAction).disabled(name.isEmpty)
            }
        }.padding(23).frame(width:370)
    }
}

struct PasswordPanel: View {
    @ObservedObject var model: Model
    var settings = false
    @State private var password = ""
    @State private var confirmation = ""
    @State private var remember = true
    @State private var error = ""
    @FocusState private var focus: Bool
    var body: some View {
        VStack(alignment: .leading,spacing:14) {
            Label(settings ? "ZIPのパスワード設定" : "1PasswordのZIPを暗号化", systemImage:"lock.fill").font(.title3.bold())
            if !settings, let batch = model.pending {
                Text("\(batch.queue.items.count)件 ・ \(quantity(batch.queue.total)) → \(batch.root.lastPathComponent)").foregroundStyle(.secondary)
            }
            SecureField("バックアップ専用の長いパスワード", text:$password).focused($focus)
            SecureField("確認のため、もう一度入力", text:$confirmation)
            if !settings { Toggle("このMacのキーチェーンに保存",isOn:$remember) }
            Text(settings && model.remembered ? "変更は次回の保存から有効です。過去のZIPを開くには変更前のパスワードが必要です。" : "復元時に必要です。1Passwordの外にも控えてください。")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            if !error.isEmpty { Text(error).foregroundStyle(.red).fixedSize(horizontal:false,vertical:true) }
            HStack {
                Spacer()
                Button("キャンセル") { model.abandonPrompt() }.keyboardShortcut(.cancelAction)
                Button(settings ? "キーチェーンに保存" : "保存を開始") {
                    guard !password.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty, !password.utf8.contains(0)
                    else { error = "パスワードを入力してください。"; return }
                    guard password.utf8.elementsEqual(confirmation.utf8) else { error = "入力が一致しません。"; return }
                    do {
                        if settings { try model.setPassword(password); model.sheet = nil }
                        else { try model.submit(password, remember: remember) }
                    } catch { self.error = error.localizedDescription + (settings ? "" : " 保存のチェックを外して再試行できます。") }
                }.keyboardShortcut(.defaultAction).disabled(password.isEmpty || confirmation.isEmpty)
            }
        }.padding(24).frame(width:395).onAppear { focus = true }
    }
}

struct Options: View {
    @ObservedObject var model: Model
    @State private var editing = false
    @State private var forget = false
    @State private var message = ""
    var body: some View {
        if editing {
            PasswordPanel(model: model,settings:true)
        } else {
            VStack(alignment:.leading,spacing:14) {
                Text("保存設定").font(.title3.bold())
                Label("1PasswordのZIPパスワード",systemImage:"lock.fill").font(.headline)
                Text(model.remembered ? "このMacのキーチェーンに保存済み" : "暗号化するときに毎回入力します。").foregroundStyle(.secondary)
                HStack {
                    Button(model.remembered ? "変更…" : "設定…") { editing = true }.disabled(model.target == nil)
                    if model.remembered { Button("記憶を解除…") { forget = true } }
                }
                if !message.isEmpty { Text(message).foregroundStyle(.red) }
                Divider()
                Text("Googleの保存先").font(.headline)
                Text("外した枠のSSD上のデータは残ります。同じ名前で再追加できます。").font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                ScrollView {
                    VStack {
                        ForEach(model.names,id:\.self) { name in
                            HStack {
                                Label(name,systemImage:"folder").lineLimit(1)
                                Spacer()
                                Button("枠を外す") { model.names.removeAll { $0 == name } }
                                    .disabled(!model.queue.files(.google(name)).isEmpty)
                            }
                        }
                    }
                }.frame(height:min(120,CGFloat(model.names.count*34)))
                Text("保存先ごとに最新3世代を残せます。古い世代をゴミ箱に移す前に確認します。")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                HStack { Spacer(); Button("完了") { model.sheet = nil }.keyboardShortcut(.defaultAction) }
            }.padding(23).frame(width:395)
            .alert("保存したパスワードをキーチェーンから削除しますか？",isPresented:$forget) {
                Button("キャンセル",role:.cancel) {}
                Button("削除",role:.destructive) {
                    do { try model.forgetPassword() }
                    catch { message = error.localizedDescription }
                }
            } message: { Text("以前のZIPに必要なパスワードを別に控えてあることを確認してください。") }
        }
    }
}
