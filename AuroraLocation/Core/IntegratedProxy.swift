import Foundation

@MainActor
enum IntegratedProxy {
    static let appGroup = "group.com.auroraleelabs.AuroraVPN"
    private static let directoryName = "AuroraLocationProxy"
    private static let configurationName = "config.yaml"
    private static let maximumSize = 4 * 1024 * 1024

    static var isAvailable: Bool {
        guard let plugins = Bundle.main.builtInPlugInsURL else { return false }
        return FileManager.default.fileExists(atPath: plugins.appendingPathComponent("HakoClientExtension.appex").path)
            && container != nil
    }

    static var subscriptionDisplay: String? {
        subscriptionURL?.host
    }

    static var hasConfiguration: Bool {
        guard let container else { return false }
        let directory = container.appendingPathComponent(directoryName, isDirectory: true)
        return FileManager.default.fileExists(atPath: directory.appendingPathComponent(configurationName).path)
            || FileManager.default.fileExists(atPath: container.appendingPathComponent(configurationName).path)
    }

    static func probeInternet() async -> Bool {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 6
        configuration.timeoutIntervalForResource = 8
        let session = URLSession(configuration: configuration, delegate: NoSubscriptionRedirect(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        var request = URLRequest(url: URL(string: "https://www.gstatic.com/generate_204")!)
        request.httpMethod = "HEAD"
        guard let (_, response) = try? await session.data(for: request) else { return false }
        return (response as? HTTPURLResponse)?.statusCode == 204
    }

    static func start() async throws {
        guard isAvailable else { throw AuroraLocationError.integratedProxyUnavailable }
        let directory = try configurationDirectory()
        let target = directory.appendingPathComponent(configurationName)
        if !FileManager.default.fileExists(atPath: target.path),
           let legacy = container?.appendingPathComponent(configurationName),
           FileManager.default.fileExists(atPath: legacy.path),
           let data = try? Data(contentsOf: legacy), isConfiguration(data) {
            // Import a copy once. The legacy App keeps its own source and runtime preferences.
            try data.write(to: target, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
        guard FileManager.default.fileExists(atPath: target.path) else {
            throw AuroraLocationError.integratedProxyConfigurationMissing
        }
        do {
            try await LocalDeviceTunnel.start(.proxy)
        } catch {
            throw AuroraLocationError.integratedProxyStartFailed
        }
    }

    static func refreshSubscription(_ input: String) async throws {
        guard isAvailable else { throw AuroraLocationError.integratedProxyUnavailable }
        let provided = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = provided.isEmpty ? subscriptionURL : URL(string: provided),
              validSubscriptionURL(url) else { throw AuroraLocationError.integratedProxyURLInvalid }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue("clash.meta", forHTTPHeaderField: "User-Agent")
        let session = URLSession(configuration: .ephemeral, delegate: NoSubscriptionRedirect(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              http.expectedContentLength <= Int64(maximumSize) else {
            throw AuroraLocationError.integratedProxySubscriptionFailed
        }
        var data = Data()
        for try await byte in bytes {
            guard data.count < maximumSize else { throw AuroraLocationError.integratedProxySubscriptionFailed }
            data.append(byte)
        }
        guard isConfiguration(data) else { throw AuroraLocationError.integratedProxySubscriptionFailed }
        let directory = try configurationDirectory()
        let protection: Data.WritingOptions = [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
        let config = directory.appendingPathComponent(configurationName)
        let oldData = FileManager.default.fileExists(atPath: config.path) ? try Data(contentsOf: config) : nil
        try data.write(to: config, options: protection)
        do {
            try Data(url.absoluteString.utf8).write(to: directory.appendingPathComponent("subscription-url"), options: protection)
        } catch {
            if let oldData {
                try oldData.write(to: config, options: protection)
            } else {
                try FileManager.default.removeItem(at: config)
            }
            throw error
        }
    }

    private static var container: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)
    }

    private static var subscriptionURL: URL? {
        guard let directory = try? configurationDirectory(),
              let value = try? String(contentsOf: directory.appendingPathComponent("subscription-url"), encoding: .utf8)
        else { return nil }
        return URL(string: value)
    }

    private static func configurationDirectory() throws -> URL {
        guard let directory = container?.appendingPathComponent(directoryName, isDirectory: true) else {
            throw AuroraLocationError.integratedProxyUnavailable
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private static func validSubscriptionURL(_ url: URL) -> Bool {
        url.scheme == "https" && url.host?.isEmpty == false && url.user == nil && url.password == nil && url.fragment == nil
    }

    private static func isConfiguration(_ data: Data) -> Bool {
        guard !data.isEmpty, data.count <= maximumSize,
              let text = String(data: data, encoding: .utf8), !text.contains("\0") else { return false }
        return text.split(whereSeparator: \.isNewline).contains { $0.hasPrefix("proxies:") }
            && text.split(whereSeparator: \.isNewline).contains { $0.hasPrefix("rules:") }
    }
}

private final class NoSubscriptionRedirect: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
