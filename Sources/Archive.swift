import Foundation

struct Problem: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

final class Transfer {
    enum Phase: String {
        case encrypt = "暗号化中"
        case copy = "コピー中"
        case verify = "照合中"
    }

    private let stop = NSLock()
    private var cancelled = false
    var isCancelled: Bool { stop.withLock { cancelled } }
    func cancel() { stop.withLock { cancelled = true } }
    func check() throws {
        if isCancelled { throw CancellationError() }
    }

    var begin: (Input) -> Void = { _ in }
    let update: (Phase, Double) -> Void
    init(update: @escaping (Phase, Double) -> Void) { self.update = update }

    // libzip streams directly to a temporary file beside the destination.
    func encrypt(_ source: URL, to target: URL, entry: String, password: String) throws {
        guard !password.isEmpty, !password.utf8.contains(0) else { throw Problem("パスワードを確認してください。") }
        guard let archive = zip_open(target.path, ZIP_CREATE | ZIP_EXCL, nil) else {
            throw Problem("保存先にZIPを作れません。SSDのアクセス権を確認してください。")
        }
        var closed = false
        defer { if !closed { zip_discard(archive) } }
        guard let input = zip_source_file(archive, source.path, 0, 0) else {
            throw Problem("元ファイルを開けません。")
        }
        guard zip_file_add(archive, entry, input, ZIP_FL_ENC_UTF_8) == 0 else {
            zip_source_free(input)
            throw Problem("ZIPにファイルを追加できません。")
        }
        let state = Unmanaged.passUnretained(self).toOpaque()
        guard zip_set_file_compression(archive, 0, ZIP_CM_STORE, 0) == 0,
              zip_file_set_encryption(archive, 0, UInt16(ZIP_EM_AES_256), password) == 0,
              zip_register_progress_callback_with_state(archive, 0.0005, { _, fraction, state in
                  Unmanaged<Transfer>.fromOpaque(state!).takeUnretainedValue().update(.encrypt, fraction)
              }, nil, state) == 0,
              zip_register_cancel_callback_with_state(archive, { _, state in
                  Unmanaged<Transfer>.fromOpaque(state!).takeUnretainedValue().isCancelled ? 1 : 0
              }, nil, state) == 0 else {
            throw Problem("AES-256の準備に失敗しました。")
        }
        update(.encrypt, 0)
        if zip_close(archive) != 0 {
            try check()
            throw Problem("暗号化できませんでした。\n" + String(cString: zip_strerror(archive)))
        }
        closed = true
    }

    private let chunk = 1024 * 1024
    func copy(_ source: URL, to target: URL, size: Int64) throws {
        let input = try FileHandle(forReadingFrom: source)
        defer { try? input.close() }
        let fd = open(target.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        var offset: Int64 = 0
        while offset < size {
            try check()
            guard let data = try input.read(upToCount: chunk), !data.isEmpty else { throw Problem("元ファイルを読み取れません。") }
            try file.write(contentsOf: data)
            offset += Int64(data.count)
            update(.copy, Double(offset) / Double(size))
        }
        try file.synchronize()
        try file.close()
    }

    // Read the entire result back, comparing the decrypted bytes to the original.
    func verify(_ source: URL, target: URL, password: String?, size: Int64) throws {
        let mismatch = Problem("保存した内容が元ファイルと一致しません。")
        let input = try FileHandle(forReadingFrom: source)
        defer { try? input.close() }
        var archive: OpaquePointer?
        var member: OpaquePointer?
        var plain: FileHandle?
        defer {
            if let member { zip_fclose(member) }
            if let archive { zip_discard(archive) }
            try? plain?.close()
        }
        if let password {
            archive = zip_open(target.path, ZIP_RDONLY, nil)
            var info = zip_stat_t()
            guard let archive, zip_get_num_entries(archive, 0) == 1,
                  zip_stat_index(archive, 0, 0, &info) == 0,
                  info.encryption_method == ZIP_EM_AES_256, info.size == UInt64(size)
            else { throw mismatch }
            member = zip_fopen_index_encrypted(archive, 0, 0, password)
            guard member != nil else { throw mismatch }
        } else {
            plain = try FileHandle(forReadingFrom: target)
        }
        var buffer = Data(count: chunk)
        var offset: Int64 = 0
        update(.verify, 0)
        while offset < size {
            try check()
            guard let bytes = try input.read(upToCount: chunk), !bytes.isEmpty else { throw mismatch }
            if let member {
                let count = buffer.withUnsafeMutableBytes { zip_fread(member, $0.baseAddress!, UInt64(bytes.count)) }
                guard count == bytes.count, bytes == buffer.prefix(bytes.count) else { throw mismatch }
            } else {
                guard try plain?.read(upToCount: bytes.count) == bytes else { throw mismatch }
            }
            offset += Int64(bytes.count)
            update(.verify, Double(offset) / Double(size))
        }
        guard offset == size, (try input.read(upToCount: 1))?.isEmpty != false else { throw mismatch }
        if let handle = member {
            var byte: UInt8 = 0
            guard zip_fread(handle, &byte, 1) == 0 else { throw mismatch }
            member = nil
            guard zip_fclose(handle) == 0 else { throw mismatch }
        } else if (try plain?.read(upToCount: 1))?.isEmpty == false {
            throw mismatch
        }
    }
}
