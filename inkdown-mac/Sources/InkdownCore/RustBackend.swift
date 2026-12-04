import CInkdownBackend
import Foundation

enum RustBackendError: LocalizedError {
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .failed(let message): message
        }
    }
}

/// A thin, stateless bridge to the Rust vault engine. The Rust side serialises
/// writes, so calls are safe from the autosave queue and the main thread.
struct RustBackend: Sendable {
    let vaultURL: URL

    func call(_ operation: String, _ parameters: [String: Any] = [:]) throws -> Any {
        var request = parameters
        request["op"] = operation
        request["vault"] = vaultURL.path
        let data = try JSONSerialization.data(withJSONObject: request)
        let text = String(decoding: data, as: UTF8.self)
        let response = text.withCString { pointer -> String? in
            guard let raw = inkdown_backend_call(pointer) else { return nil }
            defer { inkdown_backend_free(raw) }
            return String(cString: raw)
        }
        return try decodeResponse(response)
    }

    func storeImage(_ data: Data, fileExtension: String, date: Date) throws -> String {
        let timestamp = date.timeIntervalSince1970
        let response = vaultURL.path.withCString { vaultPointer in
            fileExtension.withCString { extensionPointer in
                data.withUnsafeBytes { buffer -> String? in
                    let bytes = buffer.bindMemory(to: UInt8.self).baseAddress
                    guard let raw = inkdown_backend_store_image(
                        vaultPointer,
                        extensionPointer,
                        timestamp,
                        bytes,
                        data.count
                    ) else { return nil }
                    defer { inkdown_backend_free(raw) }
                    return String(cString: raw)
                }
            }
        }
        let payload = try decodeResponse(response)
        return try decode(BackendNameResult.self, from: payload).name
    }

    func decode<T: Decodable>(_ type: T.Type, from value: Any) throws -> T {
        let data = try JSONSerialization.data(withJSONObject: value)
        return try JSONDecoder().decode(type, from: data)
    }

    private func decodeResponse(_ response: String?) throws -> Any {
        guard let response,
              let data = response.data(using: .utf8),
              let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw RustBackendError.failed("The Rust vault backend returned an unreadable response.")
        }
        guard object["ok"] as? Bool == true else {
            throw RustBackendError.failed(
                object["error"] as? String ?? "The Rust vault backend reported an error."
            )
        }
        return object["data"] ?? NSNull()
    }
}

struct BackendDocument: Decodable {
    let text: String
    let url: String
    let folder: String
}

struct BackendLoadReport: Decodable {
    let documents: [BackendDocument]
    let errors: [String]
}

struct BackendDocumentList: Decodable {
    let documents: [BackendDocument]
}

struct BackendSaveResult: Decodable {
    let url: String
    let skipped: Bool
}

struct BackendURLList: Decodable {
    let urls: [String]
}

struct BackendURLResult: Decodable {
    let url: String
}

struct BackendPathResult: Decodable {
    let path: String
}

struct BackendFolderList: Decodable {
    let folders: [String]
}

struct BackendNameResult: Decodable {
    let name: String
}

struct BackendRemovedResult: Decodable {
    let removed: [String]
}

struct BackendTemplate: Decodable {
    let name: String
    let text: String
}

struct BackendTemplateList: Decodable {
    let templates: [BackendTemplate]
}
