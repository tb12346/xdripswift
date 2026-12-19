//
//  AttentionNightscoutConnectionStore.swift
//  xdrip
//
//  DEBUG-only credential boundary for an explicit, future local historical
//  replay download. It does not make network requests or retain health data.
//

import Foundation
import Security

struct AttentionNightscoutConnection: Equatable {
    let baseURL: URL
    fileprivate let readableToken: String
}

enum AttentionNightscoutConnectionStoreError: LocalizedError, Equatable {
    case invalidBaseURL
    case emptyToken
    case storageUnavailable

    var errorDescription: String? {
        switch self {
        case .invalidBaseURL:
            return "Enter an HTTPS Nightscout site address without a path, query, or token."
        case .emptyToken:
            return "Enter a dedicated Nightscout readable token."
        case .storageUnavailable:
            return "The device could not securely save the Nightscout connection."
        }
    }
}

/// Stores a user-entered read-only Nightscout connection in the device
/// Keychain. The token is never returned to the UI and is never logged.
final class AttentionNightscoutConnectionStore {
    static let shared = AttentionNightscoutConnectionStore()

    private let service: String
    private let account = "nightscout-readable-connection"

    init(service: String = "com.RNX44PP998.xdripswift.attention-engine.nightscout") {
        self.service = service
    }

    func save(baseURLInput: String, readableToken: String) throws -> URL {
        guard let baseURL = Self.normalizedBaseURL(from: baseURLInput) else {
            throw AttentionNightscoutConnectionStoreError.invalidBaseURL
        }
        let token = readableToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else { throw AttentionNightscoutConnectionStoreError.emptyToken }

        let payload = StoredConnection(baseURL: baseURL.absoluteString, readableToken: token)
        guard let data = try? JSONEncoder().encode(payload) else {
            throw AttentionNightscoutConnectionStoreError.storageUnavailable
        }
        SecItemDelete(query as CFDictionary)
        var attributes = query
        attributes[kSecValueData as String] = data
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        let status = SecItemAdd(attributes as CFDictionary, nil)
        guard status == errSecSuccess else { throw AttentionNightscoutConnectionStoreError.storageUnavailable }
        return baseURL
    }

    func load() -> AttentionNightscoutConnection? {
        var result: CFTypeRef?
        var attributes = query
        attributes[kSecReturnData as String] = true
        let status = SecItemCopyMatching(attributes as CFDictionary, &result)
        guard status == errSecSuccess,
              let data = result as? Data,
              let stored = try? JSONDecoder().decode(StoredConnection.self, from: data),
              let baseURL = Self.normalizedBaseURL(from: stored.baseURL),
              !stored.readableToken.isEmpty else { return nil }
        return .init(baseURL: baseURL, readableToken: stored.readableToken)
    }

    func remove() {
        SecItemDelete(query as CFDictionary)
    }

    static func normalizedBaseURL(from input: String) -> URL? {
        guard var components = URLComponents(string: input.trimmingCharacters(in: .whitespacesAndNewlines)),
              components.scheme?.lowercased() == "https",
              components.host != nil,
              components.user == nil,
              components.password == nil,
              components.query == nil,
              components.fragment == nil,
              components.path.isEmpty || components.path == "/" else { return nil }
        components.path = ""
        return components.url
    }

    private var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
    }

    private struct StoredConnection: Codable {
        let baseURL: String
        let readableToken: String
    }
}

/// Performs the smallest possible explicit connection check. It authenticates
/// a stored readable token but never requests glucose entries or other health
/// records. The response body is deliberately discarded and no request detail
/// is logged.
enum AttentionNightscoutReadOnlyConnectionTest {
    enum Result: Equatable {
        case testing
        case authenticated
        case rejected
        case unavailable
        case invalidConfiguration

        var userMessage: String {
            switch self {
            case .testing:
                return "Testing the read-only connection…"
            case .authenticated:
                return "Connection authenticated. No health data was downloaded."
            case .rejected:
                return "Nightscout did not accept the stored readable token. Check its role and try again."
            case .unavailable:
                return "Could not reach Nightscout. Check the site address and network, then try again."
            case .invalidConfiguration:
                return "The saved connection needs to be entered again."
            }
        }
    }

    static func test(_ connection: AttentionNightscoutConnection) async -> Result {
        guard let endpoint = authorizationURL(
            baseURL: connection.baseURL,
            readableToken: connection.readableToken
        ) else {
            return .invalidConfiguration
        }

        var request = URLRequest(url: endpoint)
        request.httpMethod = "GET"
        request.timeoutInterval = 15
        request.cachePolicy = .reloadIgnoringLocalCacheData

        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            guard let response = response as? HTTPURLResponse else { return .unavailable }
            switch response.statusCode {
            case 200 ... 299: return .authenticated
            case 401, 403: return .rejected
            default: return .unavailable
            }
        } catch {
            return .unavailable
        }
    }

    /// The token is a path component, as specified by the Nightscout v3
    /// authorization request. It is never placed in a query string.
    static func authorizationURL(baseURL: URL, readableToken: String) -> URL? {
        let token = readableToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else { return nil }
        return baseURL
            .appendingPathComponent("api")
            .appendingPathComponent("v2")
            .appendingPathComponent("authorization")
            .appendingPathComponent("request")
            .appendingPathComponent(token)
    }
}
