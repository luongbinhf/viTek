import Foundation
import VitekSession

public enum E2EESyncError: LocalizedError, Sendable {
    case emptyPassphrase
    case invalidURL
    case insecureScheme
    case httpError(Int)
    case invalidUTF8

    public var errorDescription: String? {
        switch self {
        case .emptyPassphrase:
            "Vui lòng nhập mật khẩu mã hoá E2EE trước khi đồng bộ."
        case .invalidURL:
            "Địa chỉ WebDAV không hợp lệ."
        case .insecureScheme:
            "WebDAV bắt buộc dùng kết nối HTTPS (chỉ cho phép HTTP trên localhost)."
        case .httpError(let code):
            "Máy chủ WebDAV phản hồi mã lỗi HTTP \(code)."
        case .invalidUTF8:
            "Dữ liệu trả về từ WebDAV không phải UTF-8 hợp lệ."
        }
    }
}

/// Optional zero-server end-to-end encrypted sync wrapper for `.viteksync` v1.
/// Compiled into the host apps (`viTek`, `viTekMobile`) — never into `viTekKeyboard` extension.
public enum E2EESyncManager {
    public static let defaultSyncFilename = "viTek-sync.viteksync"

    public static func syncFolder(
        fileURL: URL,
        passphrase: String,
        local: VitekBackupBundle,
        iterations: Int = VitekEncryptedBackup.defaultIterations
    ) throws -> (merged: VitekBackupBundle, createdNew: Bool) {
        let trimmed = passphrase.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw E2EESyncError.emptyPassphrase }

        let dir = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let createdNew: Bool
        let merged: VitekBackupBundle
        if FileManager.default.fileExists(atPath: fileURL.path) {
            let raw = try String(contentsOf: fileURL, encoding: .utf8)
            let remote = try VitekEncryptedBackup.open(raw, passphrase: trimmed)
            merged = VitekBackupBundle.merge(local: local, incoming: remote)
            createdNew = false
        } else {
            merged = local
            createdNew = true
        }

        let envelope = try VitekEncryptedBackup.seal(merged, passphrase: trimmed, iterations: iterations)
        try Data(envelope.utf8).write(to: fileURL, options: .atomic)
        return (merged, createdNew)
    }

    public static func syncWebDAV(
        urlString: String,
        username: String,
        password: String,
        passphrase: String,
        local: VitekBackupBundle,
        iterations: Int = VitekEncryptedBackup.defaultIterations
    ) async throws -> VitekBackupBundle {
        let trimmedPass = passphrase.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedPass.isEmpty else { throw E2EESyncError.emptyPassphrase }
        guard let url = URL(string: urlString.trimmingCharacters(in: .whitespacesAndNewlines)),
              let scheme = url.scheme?.lowercased() else {
            throw E2EESyncError.invalidURL
        }
        let host = url.host?.lowercased() ?? ""
        let isLocal = host == "127.0.0.1" || host == "localhost" || host == "::1"
        guard scheme == "https" || (scheme == "http" && isLocal) else {
            throw E2EESyncError.insecureScheme
        }

        var authHeader: String?
        if !username.isEmpty {
            let token = Data("\(username):\(password)".utf8).base64EncodedString()
            authHeader = "Basic \(token)"
        }

        var getRequest = URLRequest(url: url)
        getRequest.httpMethod = "GET"
        getRequest.timeoutInterval = 30
        if let authHeader { getRequest.setValue(authHeader, forHTTPHeaderField: "Authorization") }
        let (getData, getResp) = try await URLSession.shared.data(for: getRequest)
        guard let httpGet = getResp as? HTTPURLResponse else {
            throw E2EESyncError.httpError(0)
        }

        let merged: VitekBackupBundle
        var etag: String?
        if httpGet.statusCode == 200 {
            guard let envText = String(data: getData, encoding: .utf8) else {
                throw E2EESyncError.invalidUTF8
            }
            let remote = try VitekEncryptedBackup.open(envText, passphrase: trimmedPass)
            merged = VitekBackupBundle.merge(local: local, incoming: remote)
            etag = httpGet.value(forHTTPHeaderField: "ETag")
        } else if httpGet.statusCode == 404 {
            merged = local
        } else {
            throw E2EESyncError.httpError(httpGet.statusCode)
        }

        let envelope = try VitekEncryptedBackup.seal(merged, passphrase: trimmedPass, iterations: iterations)
        var putRequest = URLRequest(url: url)
        putRequest.httpMethod = "PUT"
        putRequest.timeoutInterval = 30
        putRequest.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        if let authHeader { putRequest.setValue(authHeader, forHTTPHeaderField: "Authorization") }
        if let etag, !etag.isEmpty { putRequest.setValue(etag, forHTTPHeaderField: "If-Match") }
        putRequest.httpBody = Data(envelope.utf8)

        let (_, putResp) = try await URLSession.shared.data(for: putRequest)
        guard let httpPut = putResp as? HTTPURLResponse else {
            throw E2EESyncError.httpError(0)
        }
        guard (200...299).contains(httpPut.statusCode) else {
            throw E2EESyncError.httpError(httpPut.statusCode)
        }
        return merged
    }
}
