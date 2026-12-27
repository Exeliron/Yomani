import Foundation

public struct AppReleaseInfo: Identifiable, Hashable, Sendable {
    public var id: String { tagName }
    public let tagName: String
    public let versionString: String
    public let title: String
    public let releaseNotes: String
    public let htmlURL: URL
    public let assetAPIURL: URL
    public let assetBrowserURL: URL
    public let assetSizeBytes: Int64
    public let publishedAt: String

    public init(
        tagName: String,
        versionString: String,
        title: String,
        releaseNotes: String,
        htmlURL: URL,
        assetAPIURL: URL,
        assetBrowserURL: URL,
        assetSizeBytes: Int64,
        publishedAt: String
    ) {
        self.tagName = tagName
        self.versionString = versionString
        self.title = title
        self.releaseNotes = releaseNotes
        self.htmlURL = htmlURL
        self.assetAPIURL = assetAPIURL
        self.assetBrowserURL = assetBrowserURL
        self.assetSizeBytes = assetSizeBytes
        self.publishedAt = publishedAt
    }

    public var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: assetSizeBytes, countStyle: .file)
    }
}

public enum AppUpdateError: Error, LocalizedError, Sendable {
    case authRequiredForPrivateRepo
    case noReleasePublished
    case missingMacOSAsset
    case networkFailure(String)
    case extractionFailed(String)
    case installFailed(String)

    public var errorDescription: String? {
        switch self {
        case .authRequiredForPrivateRepo:
            return "GitHub rejected access to releases. If the repository is private or rate-limited, paste a read-only GitHub Personal Access Token (Contents: Read-only) in Settings → Updates."
        case .noReleasePublished:
            return "No GitHub Release has been published yet."
        case .missingMacOSAsset:
            return "The latest release does not contain a Yomani-macOS.zip asset yet."
        case .networkFailure(let msg):
            return "Update check failed: \(msg)"
        case .extractionFailed(let msg):
            return "Could not unpack Yomani-macOS.zip: \(msg)"
        case .installFailed(let msg):
            return "Could not install update: \(msg)"
        }
    }
}

/// Checks GitHub Releases (supporting both private repos via Keychain PAT and public repos),
/// downloads `Yomani-macOS.zip`, unpacks it, and swaps + relaunches the installed `.app` bundle.
public enum AppUpdaterService {
    public static var currentVersionString: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "1.0.0"
    }

    public static var currentBuildNumber: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String) ?? "1"
    }

    /// Compares dotted semantic version strings (e.g. `1.0.12` > `1.0.3`, ignoring leading `v`).
    public static func isVersion(_ remote: String, newerThan local: String) -> Bool {
        let rParts = parseVersionParts(remote)
        let lParts = parseVersionParts(local)
        let count = max(rParts.count, lParts.count)
        for i in 0..<count {
            let rv = i < rParts.count ? rParts[i] : 0
            let lv = i < lParts.count ? lParts[i] : 0
            if rv != lv { return rv > lv }
        }
        return false
    }

    private static func parseVersionParts(_ raw: String) -> [Int] {
        let cleaned = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
        return cleaned.split(separator: ".").map { segment in
            let digits = segment.prefix(while: \.isNumber)
            return Int(digits) ?? 0
        }
    }

    public static func isValidRepoSlug(_ slug: String) -> Bool {
        let trimmed = slug.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty else { return false }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "._-"))
        return parts.allSatisfy { part in
            part.unicodeScalars.allSatisfy { allowed.contains($0) }
        }
    }

    public static func checkLatestRelease(
        repoSlug: String = "Exeliron/Yomani",
        token: String? = KeychainStore.loadGitHubUpdateToken()
    ) async throws -> AppReleaseInfo {
        let cleanSlug = repoSlug.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isValidRepoSlug(cleanSlug),
              let url = URL(string: "https://api.github.com/repos/\(cleanSlug)/releases/latest") else {
            throw AppUpdateError.networkFailure("Invalid repository slug '\(repoSlug)'. Expected format: owner/repo.")
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("Yomani-macOS-Updater", forHTTPHeaderField: "User-Agent")
        if let token, !token.isEmpty {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw AppUpdateError.networkFailure("Invalid HTTP response")
        }

        if http.statusCode == 404 {
            if token == nil || token?.isEmpty == true {
                throw AppUpdateError.authRequiredForPrivateRepo
            }
            throw AppUpdateError.noReleasePublished
        }
        if http.statusCode == 401 || http.statusCode == 403 {
            throw AppUpdateError.authRequiredForPrivateRepo
        }
        guard (200...299).contains(http.statusCode) else {
            throw AppUpdateError.networkFailure("HTTP \(http.statusCode)")
        }

        return try parseReleaseJSON(data)
    }

    public static func parseReleaseJSON(_ data: Data) throws -> AppReleaseInfo {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tagName = obj["tag_name"] as? String,
              let htmlStr = obj["html_url"] as? String,
              let htmlURL = URL(string: htmlStr),
              let assets = obj["assets"] as? [[String: Any]] else {
            throw AppUpdateError.noReleasePublished
        }

        let zipAsset = assets.first { asset in
            let name = (asset["name"] as? String)?.lowercased() ?? ""
            return name.contains("yomani") && name.hasSuffix(".zip")
        } ?? assets.first { (($0["name"] as? String)?.lowercased().hasSuffix(".zip") ?? false) }

        guard let zipAsset,
              let apiURLStr = zipAsset["url"] as? String,
              let apiURL = URL(string: apiURLStr),
              let browserURLStr = zipAsset["browser_download_url"] as? String,
              let browserURL = URL(string: browserURLStr) else {
            throw AppUpdateError.missingMacOSAsset
        }

        let size = (zipAsset["size"] as? NSNumber)?.int64Value ?? 0
        let versionString = tagName.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
        let title = (obj["name"] as? String) ?? "Yomani \(tagName)"
        let notes = (obj["body"] as? String) ?? ""
        let publishedAt = (obj["published_at"] as? String) ?? ""

        return AppReleaseInfo(
            tagName: tagName,
            versionString: versionString,
            title: title,
            releaseNotes: notes,
            htmlURL: htmlURL,
            assetAPIURL: apiURL,
            assetBrowserURL: browserURL,
            assetSizeBytes: size,
            publishedAt: publishedAt
        )
    }

    private final class CrossHostAuthStrippingDelegate: NSObject, URLSessionTaskDelegate, Sendable {
        func urlSession(
            _ session: URLSession,
            task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest,
            completionHandler: @escaping (URLRequest?) -> Void
        ) {
            var next = request
            if let oldHost = task.originalRequest?.url?.host?.lowercased(),
               let newHost = request.url?.host?.lowercased(),
               oldHost != newHost {
                // GitHub redirects private release assets to signed S3/Azure URLs that reject GitHub Bearer tokens.
                next.setValue(nil, forHTTPHeaderField: "Authorization")
                next.setValue("*/*", forHTTPHeaderField: "Accept")
            }
            completionHandler(next)
        }
    }

    /// Downloads the release zip, extracts `Yomani.app`, and validates the bundle.
    public static func downloadAndStageUpdate(
        release: AppReleaseInfo,
        token: String? = KeychainStore.loadGitHubUpdateToken(),
        onStage: (@Sendable (String) -> Void)? = nil
    ) async throws -> URL {
        onStage?("Downloading \(release.tagName) (\(release.formattedSize))…")

        let downloadURL = (token?.isEmpty == false) ? release.assetAPIURL : release.assetBrowserURL
        var request = URLRequest(url: downloadURL)
        request.timeoutInterval = 45
        request.setValue("application/octet-stream", forHTTPHeaderField: "Accept")
        request.setValue("Yomani-macOS-Updater", forHTTPHeaderField: "User-Agent")
        if let token, !token.isEmpty {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }

        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 90
        let delegate = CrossHostAuthStrippingDelegate()
        let session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }

        let (tempFileURL, response) = try await session.download(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let code = (response as? HTTPURLResponse)?.statusCode ?? -1
            throw AppUpdateError.networkFailure("Asset download failed (HTTP \(code)). Check that your GitHub token has Contents: Read-only on Exeliron/Yomani.")
        }

        onStage?("Extracting Yomani.app…")

        let stagingRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("yomani-update-\(UUID().uuidString)", isDirectory: true)
        let zipDest = stagingRoot.appendingPathComponent("Yomani-macOS.zip")
        let extractDir = stagingRoot.appendingPathComponent("extracted", isDirectory: true)

        try FileManager.default.createDirectory(at: extractDir, withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: tempFileURL, to: zipDest)

        let exitCode: Int32 = try await Task.detached(priority: .userInitiated) {
            let ditto = Process()
            ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            ditto.arguments = ["-xk", zipDest.path, extractDir.path]
            try ditto.run()
            ditto.waitUntilExit()
            return ditto.terminationStatus
        }.value

        guard exitCode == 0 else {
            throw AppUpdateError.extractionFailed("ditto exited with status \(exitCode)")
        }

        let extractedApp = extractDir.appendingPathComponent("Yomani.app")
        let infoPlist = extractedApp.appendingPathComponent("Contents/Info.plist")
        guard FileManager.default.fileExists(atPath: infoPlist.path) else {
            throw AppUpdateError.extractionFailed("Extracted archive does not contain a valid Yomani.app bundle.")
        }

        onStage?("Installing & relaunching Yomani…")
        return extractedApp
    }

    /// Determines the destination `.app` bundle path to replace (prefers current `.app` if inside `/Applications`,
    /// otherwise installs directly to `/Applications/Yomani.app`).
    public static func resolvedInstallDestinationURL() -> URL {
        let currentBundleURL = Bundle.main.bundleURL
        if currentBundleURL.pathExtension == "app" &&
           !currentBundleURL.path.contains("/DerivedData/") &&
           !currentBundleURL.path.contains("/.build/") {
            return currentBundleURL
        }
        return URL(fileURLWithPath: "/Applications/Yomani.app")
    }

    /// Launches a truly detached shell helper that waits for this process to quit, atomically swaps the `.app` bundle,
    /// clears any quarantine attribute, and reopens the newly updated `Yomani.app`.
    public static func launchSwapAndRelaunchHelper(
        stagedAppURL: URL,
        destinationAppURL: URL
    ) throws {
        let stagingRoot = stagedAppURL.deletingLastPathComponent().deletingLastPathComponent()
        let scriptURL = stagingRoot.appendingPathComponent("apply_yomani_update.sh")
        let pid = ProcessInfo.processInfo.processIdentifier

        let script = """
        #!/bin/bash
        set -e
        OLD_PID=\(pid)
        STAGED_APP="\(shellEscape(stagedAppURL.path))"
        TARGET_APP="\(shellEscape(destinationAppURL.path))"
        BACKUP_APP="${TARGET_APP}.yomani-backup"

        for i in $(seq 1 130); do
          if ! kill -0 "$OLD_PID" 2>/dev/null; then
            break
          fi
          sleep 0.15
        done

        if kill -0 "$OLD_PID" 2>/dev/null; then
          exit 1
        fi

        rm -rf "$BACKUP_APP"
        if [ -d "$TARGET_APP" ]; then
          mv "$TARGET_APP" "$BACKUP_APP"
        fi
        if mv "$STAGED_APP" "$TARGET_APP"; then
          rm -rf "$BACKUP_APP"
        else
          if [ -d "$BACKUP_APP" ]; then
            mv "$BACKUP_APP" "$TARGET_APP"
          fi
          exit 1
        fi

        /usr/bin/xattr -dr com.apple.quarantine "$TARGET_APP" 2>/dev/null || true
        /usr/bin/open -n "$TARGET_APP"
        rm -rf "\(shellEscape(stagingRoot.path))"
        """

        try script.write(to: scriptURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)

        // Detach completely via nohup so terminating Yomani never kills the swap script.
        let launcher = Process()
        launcher.executableURL = URL(fileURLWithPath: "/bin/sh")
        launcher.arguments = ["-c", "/usr/bin/nohup /bin/bash \"\(shellEscape(scriptURL.path))\" >/dev/null 2>&1 &"]
        try launcher.run()
        launcher.waitUntilExit()
    }

    private static func shellEscape(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "$", with: "\\$")
            .replacingOccurrences(of: "`", with: "\\`")
    }
}
