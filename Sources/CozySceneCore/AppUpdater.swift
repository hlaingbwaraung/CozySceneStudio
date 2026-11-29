import Foundation

/// Lightweight GitHub update checker & version comparator for CozyScene Studio.
public enum AppUpdateHelper {
    public static let repoURLString = "https://github.com/hlaingbwaraung/CozySceneStudio.git"
    public static let versionProbeURL = URL(
        string: "https://raw.githubusercontent.com/hlaingbwaraung/CozySceneStudio/main/install_mac.sh"
    )!

    public enum UpdateError: LocalizedError {
        case networkFailed(String)
        case versionParseFailed

        public var errorDescription: String? {
            switch self {
            case .networkFailed(let reason):
                return "Could not reach GitHub: \(reason)"
            case .versionParseFailed:
                return "Could not read latest version from GitHub repository."
            }
        }
    }

    /// Parses `CFBundleShortVersionString` from `install_mac.sh` and returns `"vX.Y.Z"`.
    public static func parseVersion(fromInstallScript script: String) -> String? {
        guard let keyRange = script.range(of: "<key>CFBundleShortVersionString</key>") else {
            return nil
        }
        let remainder = script[keyRange.upperBound...]
        guard let openRange = remainder.range(of: "<string>"),
              let closeRange = remainder[openRange.upperBound...].range(of: "</string>") else {
            return nil
        }
        let raw = remainder[openRange.upperBound..<closeRange.lowerBound]
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return nil }
        return raw.hasPrefix("v") ? raw : "v\(raw)"
    }

    /// Returns `true` if `candidate` is strictly newer than `current` (e.g. `"v1.3.2"` > `"v1.3.1"`).
    public static func isNewerVersion(_ candidate: String, than current: String) -> Bool {
        let lhs = numericComponents(of: candidate)
        let rhs = numericComponents(of: current)
        let count = max(lhs.count, rhs.count)
        for i in 0..<count {
            let a = i < lhs.count ? lhs[i] : 0
            let b = i < rhs.count ? rhs[i] : 0
            if a != b { return a > b }
        }
        return false
    }

    private static func numericComponents(of version: String) -> [Int] {
        let trimmed = version.trimmingCharacters(in: .whitespacesAndNewlines)
        let stripped = trimmed.hasPrefix("v") || trimmed.hasPrefix("V")
            ? String(trimmed.dropFirst())
            : trimmed
        return stripped.split(separator: ".").map { Int($0) ?? 0 }
    }

    /// Fetches the latest published version string (`"vX.Y.Z"`) directly from GitHub `main`.
    public static func fetchLatestVersion() async throws -> String {
        var request = URLRequest(
            url: versionProbeURL,
            cachePolicy: .reloadIgnoringLocalAndRemoteCacheData,
            timeoutInterval: 15
        )
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw UpdateError.networkFailed(error.localizedDescription)
        }
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw UpdateError.networkFailed("HTTP \(http.statusCode)")
        }
        guard let text = String(data: data, encoding: .utf8),
              let parsed = parseVersion(fromInstallScript: text) else {
            throw UpdateError.versionParseFailed
        }
        return parsed
    }
}
