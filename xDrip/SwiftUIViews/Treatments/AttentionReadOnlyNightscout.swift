import Foundation
import Security

/// Dedicated replay credential store. It is intentionally separate from V7's
/// normal Nightscout settings and never enables any upload path.
final class AttentionReadOnlyNightscout {
    struct ReplayReading: Equatable, Identifiable {
        let timestamp: Date
        let glucoseMgdl: Double

        var id: Date { timestamp }
    }

    struct ReplayDownload: Equatable {
        let readings: [ReplayReading]
        let requestedDays: Int
    }

    enum ReplayDownloadError: LocalizedError {
        case unavailableConnection
        case authorizationRejected
        case entriesRejected
        case noUsableEntries
        case networkUnavailable

        var errorDescription: String? {
            switch self {
            case .unavailableConnection: return "No saved read-only connection."
            case .authorizationRejected: return "Nightscout did not accept the read-only connection."
            case .entriesRejected: return "Nightscout could not provide glucose entries for replay."
            case .noUsableEntries: return "Nightscout returned no usable CGM entries in this preview window."
            case .networkUnavailable: return "Could not reach Nightscout. Check the site address or network."
            }
        }
    }

    static let shared = AttentionReadOnlyNightscout()
    private let service = "com.RNX44PP998.xdripswift.v7review.attention-replay"
    private let account = "readable-token"
    private let configuredMarker = "attentionReplayConnectionConfigured.v1"

    func save(urlText: String, token: String) -> String? {
        guard let url = Self.normalizedURL(urlText), !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let data = try? JSONEncoder().encode(["url": url.absoluteString, "token": token.trimmingCharacters(in: .whitespacesAndNewlines)])
        guard let data else { return nil }
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
        SecItemDelete(query as CFDictionary)
        var item = query; item[kSecValueData as String] = data; item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else { return nil }
        UserDefaults.standard.set(true, forKey: configuredMarker)
        return url.absoluteString
    }
    func savedURL() -> String? {
        var query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account, kSecReturnData as String: true]
        var result: CFTypeRef?; guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data, let value = try? JSONDecoder().decode([String: String].self, from: data) else { return nil }
        UserDefaults.standard.set(true, forKey: configuredMarker)
        return value["url"]
    }
    var wasConfigured: Bool { UserDefaults.standard.bool(forKey: configuredMarker) }
    func test() async -> String {
        do {
            _ = try await authorizedConnection()
            return "Read-only connection authenticated. No health data was downloaded."
        } catch {
            return error.localizedDescription
        }
    }

    /// Reads CGM entries only. The data remains in memory for the current replay screen.
    /// It never touches V7 sync settings, treatments, or any write endpoint.
    func downloadRecentGlucose(days: Int = 14) async -> Result<ReplayDownload, ReplayDownloadError> {
        do {
            let (base, jwt) = try await authorizedConnection()
            let cappedDays = min(max(days, 1), 14)
            let requestedSamples = min(cappedDays * 288 + 96, 4_500)
            let endpoint = base.appendingPathComponent("api").appendingPathComponent("v3").appendingPathComponent("entries")
            guard var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false) else { return .failure(.entriesRejected) }
            components.queryItems = [
                URLQueryItem(name: "sort$desc", value: "date"),
                URLQueryItem(name: "limit", value: String(requestedSamples)),
                URLQueryItem(name: "fields", value: "date,dateString,sgv,type")
            ]
            guard let url = components.url else { return .failure(.entriesRejected) }
            var request = URLRequest(url: url)
            request.timeoutInterval = 30
            request.setValue("Bearer \(jwt)", forHTTPHeaderField: "Authorization")
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let code = (response as? HTTPURLResponse)?.statusCode, (200...299).contains(code) else { return .failure(.entriesRejected) }
            let payload = try JSONDecoder().decode(EntriesResponse.self, from: data)
            let cutoff = Calendar.current.date(byAdding: .day, value: -cappedDays, to: Date()) ?? .distantPast
            let formatter = ISO8601DateFormatter()
            let readings = payload.result.compactMap { entry -> ReplayReading? in
                guard entry.type?.lowercased() != "mbg", let glucose = entry.sgv, glucose.isFinite else { return nil }
                let timestamp: Date?
                if let millis = entry.date { timestamp = Date(timeIntervalSince1970: Double(millis) / 1_000) }
                else if let dateString = entry.dateString { timestamp = formatter.date(from: dateString) }
                else { timestamp = nil }
                guard let timestamp, timestamp >= cutoff else { return nil }
                return ReplayReading(timestamp: timestamp, glucoseMgdl: glucose)
            }
            let unique = Dictionary(readings.map { ($0.timestamp, $0) }, uniquingKeysWith: { newer, _ in newer })
            let ordered = unique.values.sorted { $0.timestamp < $1.timestamp }
            guard !ordered.isEmpty else { return .failure(.noUsableEntries) }
            return .success(ReplayDownload(readings: ordered, requestedDays: cappedDays))
        } catch let error as ReplayDownloadError {
            return .failure(error)
        } catch {
            return .failure(.networkUnavailable)
        }
    }

    private func authorizedConnection() async throws -> (URL, String) {
        let values = try savedValues()
        let endpoint = values.base.appendingPathComponent("api").appendingPathComponent("v2").appendingPathComponent("authorization").appendingPathComponent("request").appendingPathComponent(values.token)
        var request = URLRequest(url: endpoint)
        request.timeoutInterval = 15
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let code = (response as? HTTPURLResponse)?.statusCode, (200...299).contains(code) else { throw ReplayDownloadError.authorizationRejected }
        guard let token = try? JSONDecoder().decode(AuthorizationResponse.self, from: data).token, !token.isEmpty else { throw ReplayDownloadError.authorizationRejected }
        return (values.base, token)
    }

    private func savedValues() throws -> (base: URL, token: String) {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account, kSecReturnData as String: true]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data,
              let values = try? JSONDecoder().decode([String: String].self, from: data),
              let base = values["url"], let token = values["token"], let url = URL(string: base) else { throw ReplayDownloadError.unavailableConnection }
        return (url, token)
    }

    private struct AuthorizationResponse: Decodable { let token: String }
    private struct EntriesResponse: Decodable { let result: [Entry] }
    private struct Entry: Decodable {
        let date: Int64?
        let dateString: String?
        let sgv: Double?
        let type: String?
    }
    private static func normalizedURL(_ text: String) -> URL? {
        guard var c = URLComponents(string: text.trimmingCharacters(in: .whitespacesAndNewlines)), c.scheme == "https", c.host != nil, c.query == nil, c.user == nil, c.password == nil, c.path.isEmpty || c.path == "/" else { return nil }; c.path = ""; return c.url
    }
}
