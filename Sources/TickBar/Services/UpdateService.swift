import AppKit
import CryptoKit
import Foundation

public struct SemanticVersion: Comparable, Equatable, Sendable, CustomStringConvertible {
    public let major: Int
    public let minor: Int
    public let patch: Int

    public var description: String {
        "\(major).\(minor).\(patch)"
    }

    public init(major: Int, minor: Int, patch: Int) {
        self.major = major
        self.minor = minor
        self.patch = patch
    }

    public init?(_ raw: String) {
        var cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("v") || cleaned.hasPrefix("V") {
            cleaned.removeFirst()
        }
        // Strip prerelease or build metadata (e.g. 0.3.0-beta.1)
        if let dashIndex = cleaned.firstIndex(of: "-") {
            cleaned = String(cleaned[..<dashIndex])
        }
        if let plusIndex = cleaned.firstIndex(of: "+") {
            cleaned = String(cleaned[..<plusIndex])
        }

        let parts = cleaned.split(separator: ".").compactMap { Int($0) }
        guard !parts.isEmpty, parts.count <= 3 else { return nil }
        self.major = parts[0]
        self.minor = parts.count > 1 ? parts[1] : 0
        self.patch = parts.count > 2 ? parts[2] : 0
    }

    public static func < (lhs: SemanticVersion, rhs: SemanticVersion) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        return lhs.patch < rhs.patch
    }
}

public struct ReleaseInfo: Equatable, Sendable {
    public let tagName: String
    public let version: SemanticVersion
    public let releasePageURL: URL
    public let zipAssetName: String?
    public let zipDownloadURL: URL?
    public let checksumURL: URL?

    public init(
        tagName: String,
        version: SemanticVersion,
        releasePageURL: URL,
        zipAssetName: String?,
        zipDownloadURL: URL?,
        checksumURL: URL?
    ) {
        self.tagName = tagName
        self.version = version
        self.releasePageURL = releasePageURL
        self.zipAssetName = zipAssetName
        self.zipDownloadURL = zipDownloadURL
        self.checksumURL = checksumURL
    }
}

public enum UpdateStatus: Equatable, Sendable {
    case idle
    case checking
    case upToDate
    case available(ReleaseInfo)
    case downloading(ReleaseInfo)
    case installing(ReleaseInfo)
    case failed(String)
}

@MainActor
public final class UpdateService: ObservableObject {
    @Published public private(set) var status: UpdateStatus = .idle

    public let currentVersionString: String
    public let currentVersion: SemanticVersion
    public let repoOwner: String
    public let repoName: String

    private var periodicCheckTask: Task<Void, Never>?
    private var clearNoticeTask: Task<Void, Never>?

    public init(
        repoOwner: String = "linxiaowang",
        repoName: String = "tickbar",
        currentVersionString: String? = nil
    ) {
        self.repoOwner = repoOwner
        self.repoName = repoName
        let bundleVersion = currentVersionString
            ?? (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String)
            ?? "0.0.0"
        self.currentVersionString = bundleVersion
        self.currentVersion = SemanticVersion(bundleVersion) ?? SemanticVersion(major: 0, minor: 0, patch: 0)
    }

    public var latestReleaseURL: URL {
        URL(string: "https://github.com/\(repoOwner)/\(repoName)/releases/latest")!
    }

    public func startBackgroundChecks() {
        periodicCheckTask?.cancel()
        periodicCheckTask = Task { [weak self] in
            // Delay initial check slightly so app startup focuses on price streams first
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            while !Task.isCancelled {
                guard let self else { break }
                await self.checkForUpdates(userInitiated: false)
                // Re-check every 6 hours
                try? await Task.sleep(nanoseconds: 6 * 3600 * 1_000_000_000)
            }
        }
    }

    public func stop() {
        periodicCheckTask?.cancel()
        periodicCheckTask = nil
        clearNoticeTask?.cancel()
        clearNoticeTask = nil
    }

    public func checkForUpdates(userInitiated: Bool) async {
        if case .downloading = status { return }
        if case .installing = status { return }

        clearNoticeTask?.cancel()
        if userInitiated {
            status = .checking
        }

        let apiURL = URL(string: "https://api.github.com/repos/\(repoOwner)/\(repoName)/releases/latest")!
        var request = URLRequest(url: apiURL)
        request.timeoutInterval = 12
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("TickBar/\(currentVersionString)", forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw UpdateError.invalidResponse
            }
            if http.statusCode == 404 {
                if userInitiated {
                    status = .upToDate
                    scheduleClearTransientStatus()
                }
                return
            }
            guard (200...299).contains(http.statusCode) else {
                throw UpdateError.httpStatus(http.statusCode)
            }
            guard let release = Self.parseReleaseJSON(data) else {
                throw UpdateError.invalidResponse
            }

            if release.version > currentVersion {
                status = .available(release)
            } else {
                if userInitiated {
                    status = .upToDate
                    scheduleClearTransientStatus()
                } else if case .available = status {
                    status = .idle
                }
            }
        } catch {
            if userInitiated {
                status = .failed("检查失败，请稍后重试")
                scheduleClearTransientStatus()
            }
        }
    }

    public func installUpdate(_ release: ReleaseInfo) async {
        guard let zipURL = release.zipDownloadURL,
              let zipName = release.zipAssetName,
              Self.isTrustedDownloadURL(zipURL) else {
            NSWorkspace.shared.open(release.releasePageURL)
            return
        }

        // Only self-replace when running inside an actual writable .app bundle
        let bundleURL = Bundle.main.bundleURL
        let parentDir = bundleURL.deletingLastPathComponent()
        guard bundleURL.pathExtension == "app",
              FileManager.default.isWritableFile(atPath: parentDir.path) else {
            NSWorkspace.shared.open(release.releasePageURL)
            return
        }

        clearNoticeTask?.cancel()
        status = .downloading(release)

        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("tickbar-update-\(UUID().uuidString)", isDirectory: true)

        do {
            try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
            let localZipURL = tempRoot.appendingPathComponent(zipName)

            var downloadRequest = URLRequest(url: zipURL)
            downloadRequest.timeoutInterval = 120
            downloadRequest.setValue("TickBar/\(currentVersionString)", forHTTPHeaderField: "User-Agent")

            let (downloadedTempURL, response) = try await URLSession.shared.download(for: downloadRequest)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                throw UpdateError.downloadFailed
            }
            try FileManager.default.moveItem(at: downloadedTempURL, to: localZipURL)

            // Verify SHA-256 against SHA256SUMS.txt if published alongside the release
            if let checksumURL = release.checksumURL, Self.isTrustedDownloadURL(checksumURL) {
                var sumRequest = URLRequest(url: checksumURL)
                sumRequest.timeoutInterval = 15
                sumRequest.setValue("TickBar/\(currentVersionString)", forHTTPHeaderField: "User-Agent")
                if let (sumData, sumResp) = try? await URLSession.shared.data(for: sumRequest),
                   let sumHTTP = sumResp as? HTTPURLResponse,
                   (200...299).contains(sumHTTP.statusCode),
                   let sumText = String(data: sumData, encoding: .utf8),
                   let expectedHash = Self.parseChecksum(for: zipName, from: sumText) {
                    let actualHash = try Self.sha256Hex(of: localZipURL)
                    guard actualHash.lowercased() == expectedHash.lowercased() else {
                        throw UpdateError.checksumMismatch
                    }
                }
            }

            status = .installing(release)

            let extractDir = tempRoot.appendingPathComponent("extracted", isDirectory: true)
            try FileManager.default.createDirectory(at: extractDir, withIntermediateDirectories: true)

            try await Self.runProcess(
                executable: "/usr/bin/ditto",
                arguments: ["-xk", localZipURL.path, extractDir.path]
            )

            let newAppURL = extractDir.appendingPathComponent("TickBar.app", isDirectory: true)
            let newBinaryURL = newAppURL.appendingPathComponent("Contents/MacOS/TickBar")
            guard FileManager.default.fileExists(atPath: newBinaryURL.path) else {
                throw UpdateError.invalidBundle
            }

            // Clear quarantine on the extracted bundle before replacing
            _ = try? await Self.runProcess(
                executable: "/usr/bin/xattr",
                arguments: ["-cr", newAppURL.path]
            )

            try Self.launchSelfReplaceScript(
                currentPID: ProcessInfo.processInfo.processIdentifier,
                targetAppURL: bundleURL,
                newAppURL: newAppURL,
                tempRootURL: tempRoot
            )

            NSApp.terminate(nil)
        } catch {
            try? FileManager.default.removeItem(at: tempRoot)
            status = .failed(error.localizedDescription)
            scheduleClearTransientStatus(seconds: 5)
        }
    }

    public func openReleasePage(_ release: ReleaseInfo? = nil) {
        NSWorkspace.shared.open(release?.releasePageURL ?? latestReleaseURL)
    }

    // MARK: - Parsing & Helpers (Testable)

    nonisolated public static func parseReleaseJSON(_ data: Data) -> ReleaseInfo? {
        guard let payload = try? JSONDecoder().decode(GitHubReleasePayload.self, from: data),
              let version = SemanticVersion(payload.tagName),
              let pageURL = URL(string: payload.htmlURL) else {
            return nil
        }

        let zipAsset = payload.assets.first { asset in
            asset.name.lowercased().hasSuffix(".zip") && asset.name.lowercased().contains("tickbar")
        }
        let checksumAsset = payload.assets.first { asset in
            asset.name.uppercased() == "SHA256SUMS.TXT"
        }

        return ReleaseInfo(
            tagName: payload.tagName,
            version: version,
            releasePageURL: pageURL,
            zipAssetName: zipAsset?.name,
            zipDownloadURL: zipAsset.flatMap { URL(string: $0.browserDownloadURL) },
            checksumURL: checksumAsset.flatMap { URL(string: $0.browserDownloadURL) }
        )
    }

    nonisolated public static func parseChecksum(for fileName: String, from content: String) -> String? {
        for rawLine in content.split(whereSeparator: \.isNewline) {
            let parts = rawLine.split(whereSeparator: { $0 == " " || $0 == "\t" })
            guard parts.count >= 2 else { continue }
            let hash = String(parts[0])
            let name = String(parts[1]).trimmingCharacters(in: CharacterSet(charactersIn: "*"))
            if name == fileName && hash.count == 64 {
                return hash
            }
        }
        return nil
    }

    nonisolated public static func isTrustedDownloadURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased() else {
            return false
        }
        return host == "github.com"
            || host.hasSuffix(".githubusercontent.com")
            || host.hasSuffix(".github.com")
    }

    private static func sha256Hex(of fileURL: URL) throws -> String {
        let data = try Data(contentsOf: fileURL)
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private static func runProcess(executable: String, arguments: [String]) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: executable)
            process.arguments = arguments
            process.terminationHandler = { proc in
                if proc.terminationStatus == 0 {
                    continuation.resume()
                } else {
                    continuation.resume(throwing: UpdateError.installFailed)
                }
            }
            do {
                try process.run()
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }

    private static func launchSelfReplaceScript(
        currentPID: Int32,
        targetAppURL: URL,
        newAppURL: URL,
        tempRootURL: URL
    ) throws {
        let script = """
        #!/bin/sh
        PID="$1"
        TARGET="$2"
        NEW_APP="$3"
        TEMP_ROOT="$4"
        BACKUP="${TEMP_ROOT}/TickBar.app.backup"

        i=0
        while kill -0 "$PID" 2>/dev/null && [ "$i" -lt 100 ]; do
          sleep 0.1
          i=$((i + 1))
        done

        if [ -d "$TARGET" ]; then
          mv "$TARGET" "$BACKUP" || exit 1
        fi

        if mv "$NEW_APP" "$TARGET"; then
          /usr/bin/xattr -cr "$TARGET" >/dev/null 2>&1 || true
          /usr/bin/open "$TARGET"
          rm -rf "$TEMP_ROOT"
        else
          if [ -d "$BACKUP" ]; then
            mv "$BACKUP" "$TARGET" >/dev/null 2>&1 || true
          fi
          exit 1
        fi
        """

        let scriptURL = tempRootURL.appendingPathComponent("apply_update.sh")
        try script.write(to: scriptURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [
            scriptURL.path,
            String(currentPID),
            targetAppURL.path,
            newAppURL.path,
            tempRootURL.path
        ]
        try process.run()
    }

    private func scheduleClearTransientStatus(seconds: UInt64 = 3) {
        clearNoticeTask?.cancel()
        clearNoticeTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: seconds * 1_000_000_000)
            guard !Task.isCancelled, let self else { return }
            switch self.status {
            case .upToDate, .failed:
                self.status = .idle
            default:
                break
            }
        }
    }
}

private enum UpdateError: LocalizedError {
    case invalidResponse
    case httpStatus(Int)
    case downloadFailed
    case checksumMismatch
    case invalidBundle
    case installFailed

    var errorDescription: String? {
        switch self {
        case .invalidResponse: return "解析版本信息失败"
        case .httpStatus(let code): return "检查更新失败 (HTTP \(code))"
        case .downloadFailed: return "下载更新包失败"
        case .checksumMismatch: return "安装包校验失败"
        case .invalidBundle: return "更新包内容异常"
        case .installFailed: return "解压安装失败"
        }
    }
}

private struct GitHubReleasePayload: Decodable {
    let tagName: String
    let htmlURL: String
    let assets: [GitHubAssetPayload]

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case htmlURL = "html_url"
        case assets
    }
}

private struct GitHubAssetPayload: Decodable {
    let name: String
    let browserDownloadURL: String

    enum CodingKeys: String, CodingKey {
        case name
        case browserDownloadURL = "browser_download_url"
    }
}
