import AppKit
import Foundation
import CryptoKit
import Darwin

/// Canonical public release versions. Pre-releases and malformed versions are
/// intentionally not installed by the stable update channel.
struct GooseUpdateVersion: Comparable, CustomStringConvertible, Sendable {
    let major: UInt32
    let minor: UInt32
    let patch: UInt32

    init?(_ raw: String, allowTag: Bool = false) {
        let value = allowTag && raw.hasPrefix("v") ? String(raw.dropFirst()) : raw
        let parts = value.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3 else { return nil }
        let n = parts.compactMap { part -> UInt32? in
            guard !part.isEmpty, part.utf8.allSatisfy({ $0 >= 48 && $0 <= 57 }),
                  part.count == 1 || part.first != "0" else { return nil }
            return UInt32(part)
        }
        guard n.count == 3 else { return nil }
        (major, minor, patch) = (n[0], n[1], n[2])
    }
    var description: String { "\(major).\(minor).\(patch)" }
    static func < (lhs: Self, rhs: Self) -> Bool {
        (lhs.major, lhs.minor, lhs.patch) < (rhs.major, rhs.minor, rhs.patch)
    }
}

enum GooseUpdateCheckPolicy {
    static let interval:TimeInterval=60*60
    static func isSkipped(_ version:GooseUpdateVersion,stored:String?)->Bool {
        stored.flatMap{GooseUpdateVersion($0,allowTag:true)} == version
    }
}

enum GooseUpdateError: LocalizedError {
    case badResponse, tooLarge, invalidRelease, invalidSignature, invalidManifest
    case integrityMismatch, unsupportedInstallLocation, alteredInstallation, installerFailed(String)
    var errorDescription: String? {
        switch self {
        case .badResponse: return "Не удалось прочитать релиз на GitHub."
        case .tooLarge: return "Пакет обновления превышает допустимый размер."
        case .invalidRelease: return "Релиз не содержит полный подписанный комплект обновления."
        case .invalidSignature: return "Подпись обновления не подтверждена. Установка отменена."
        case .invalidManifest: return "Состав обновления не соответствует выбранной версии."
        case .integrityMismatch: return "Контрольная сумма пакета не совпадает. Установка отменена."
        case .unsupportedInstallLocation: return "Автоматическая замена возможна только в папке Applications."
        case .alteredInstallation: return "Установленный экземпляр изменился. Обновление не будет перезаписывать его автоматически."
        case .installerFailed(let reason): return reason
        }
    }
}

struct GooseUpdateManifest: Decodable, Sendable {
    let schema: Int
    let version: String
    let asset: String
    let size: Int64
    let sha256: String
    let bundleIdentifier: String
    let architecture: String

    static let bundleID = "dev.foxonwave.contextgoose"
    static let maximumPackageBytes: Int64 = 150 * 1024 * 1024
    static let publicKey = "2g5knE7Yx5O+QktKSCT+k1HEYpfw19J5P93KuoSQjEM="
    static func assetName(for version: GooseUpdateVersion) -> String {
        "Yet-Another-Goose-v\(version)-macOS-arm64.dmg"
    }
    static func verify(bytes: Data, signature: Data, version: GooseUpdateVersion,
                       trustedKey: String = publicKey) throws -> Self {
        guard bytes.count <= 16 * 1024, signature.count <= 512,
              let keyBytes = Data(base64Encoded: trustedKey),
              let key = try? Curve25519.Signing.PublicKey(rawRepresentation: keyBytes),
              let encoded = String(data: signature, encoding: .utf8),
              let sig = Data(base64Encoded: encoded.trimmingCharacters(in: .whitespacesAndNewlines)),
              sig.count == 64, key.isValidSignature(sig, for: bytes)
        else { throw GooseUpdateError.invalidSignature }
        let manifest: Self
        do { manifest = try JSONDecoder().decode(Self.self, from: bytes) }
        catch { throw GooseUpdateError.invalidManifest }
        guard manifest.schema == 1,
              GooseUpdateVersion(manifest.version) == version,
              manifest.version == version.description,
              manifest.asset == assetName(for: version),
              manifest.bundleIdentifier == bundleID, manifest.architecture == "arm64",
              manifest.size > 0, manifest.size <= maximumPackageBytes,
              manifest.sha256.utf8.count == 64,
              manifest.sha256.utf8.allSatisfy({ ($0 >= 48 && $0 <= 57) || ($0 >= 97 && $0 <= 102) })
        else { throw GooseUpdateError.invalidManifest }
        return manifest
    }
    func verifyFile(_ file: URL) throws {
        let properties = try file.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey])
        guard properties.isRegularFile == true, properties.isSymbolicLink != true,
              Int64(properties.fileSize ?? -1) == size else { throw GooseUpdateError.integrityMismatch }
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let data = try handle.read(upToCount: 1024 * 1024), !data.isEmpty { hasher.update(data: data) }
        let actual = hasher.finalize().map{ String(format: "%02x", $0) }.joined()
        guard actual == sha256 else { throw GooseUpdateError.integrityMismatch }
    }
}

/// Download fractions use the signed package size. Installation uses completed
/// checkpoints instead of invented elapsed-time estimates.
enum GooseUpdateProgress: Equatable, Sendable {
    case downloading(received: Int64, total: Int64)
    case verifyingDownload
    case installing(InstallStep)

    enum InstallStep: Int, CaseIterable, Sendable {
        case preflight, mount, verifySource, stage, verifyStage, replace, verifyInstalled, restart

        var title: String {
            switch self {
            case .preflight: return "Проверяю пакет и место установки"
            case .mount: return "Открываю образ диска"
            case .verifySource: return "Проверяю подпись приложения"
            case .stage: return "Копирую новую версию"
            case .verifyStage: return "Проверяю новую копию"
            case .replace: return "Безопасно заменяю приложение"
            case .verifyInstalled: return "Проверяю установленную версию"
            case .restart: return "Перезапускаю гуся"
            }
        }
    }

    var fraction: Double? {
        switch self {
        case let .downloading(received, total):
            return total > 0 ? min(1, max(0, Double(received) / Double(total))) : nil
        case .verifyingDownload: return nil
        case let .installing(step):
            // Each bar division represents a finished checkpoint, not work-time.
            return Double(step.rawValue) / Double(InstallStep.restart.rawValue)
        }
    }
    var title: String {
        switch self {
        case .downloading: return "Скачиваю обновление"
        case .verifyingDownload: return "Проверяю целостность скачанного файла"
        case let .installing(step): return step.title
        }
    }
    var detail: String {
        switch self {
        case let .downloading(received, total):
            let formatter = ByteCountFormatter()
            formatter.countStyle = .file
            formatter.allowedUnits = [.useBytes, .useKB, .useMB]
            let percent = Int((fraction ?? 0) * 100)
            return "\(formatter.string(fromByteCount: received)) из \(formatter.string(fromByteCount: total)) · \(percent)%"
        case .verifyingDownload: return "Проверка SHA-256 перед установкой"
        case let .installing(step):
            return "Установка · этап \(step.rawValue + 1) из \(InstallStep.allCases.count)"
        }
    }
    private var order: Int {
        switch self {
        case .downloading: return 0
        case .verifyingDownload: return 1
        case let .installing(step): return 2 + step.rawValue
        }
    }
    func follows(_ previous: Self) -> Bool {
        if order != previous.order { return order > previous.order }
        if case let .downloading(received, total) = self,
           case let .downloading(oldReceived, oldTotal) = previous {
            return total == oldTotal && received >= oldReceived
        }
        return true
    }
}

/// Non-modal native UI stays responsive while the package is read, verified,
/// mounted and swapped on background work. It is not a cancellable installer:
/// closing or cancelling in the middle of the atomic swap is not offered.
@MainActor
final class GooseUpdateProgressWindow {
    let panel: NSPanel
    private let heading = NSTextField(labelWithString: "")
    private let detail = NSTextField(labelWithString: "")
    private let bar = NSProgressIndicator()
    private let verificationBar = NSProgressIndicator()
    private(set) var progress: GooseUpdateProgress

    init(version: String, size: Int64) {
        progress = .downloading(received: 0, total: size)
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 410, height: 168),
                        styleMask: [.titled], backing: .buffered, defer: false)
        panel.title = "Обновление Yet Another Goose"
        panel.isReleasedWhenClosed = false
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.center()

        let root = NSView()
        panel.contentView = root
        let icon = NSImageView(image: NSApp.applicationIconImage)
        icon.imageScaling = .scaleProportionallyUpOrDown
        let versionLabel = NSTextField(labelWithString: "Yet Another Goose " + version)
        versionLabel.font = .systemFont(ofSize: 17, weight: .semibold)
        heading.font = .systemFont(ofSize: 13, weight: .medium)
        detail.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        detail.textColor = .secondaryLabelColor
        bar.style = .bar
        bar.minValue = 0
        bar.maxValue = 1
        bar.isDisplayedWhenStopped = true
        bar.isIndeterminate = false
        verificationBar.style = .bar
        verificationBar.isIndeterminate = true
        verificationBar.isHidden = true
        for view in [icon, versionLabel, heading, bar, verificationBar, detail] {
            view.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(view)
        }
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            icon.topAnchor.constraint(equalTo: root.topAnchor, constant: 24),
            icon.widthAnchor.constraint(equalToConstant: 48),
            icon.heightAnchor.constraint(equalToConstant: 48),
            versionLabel.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 14),
            versionLabel.topAnchor.constraint(equalTo: icon.topAnchor, constant: 2),
            versionLabel.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20),
            heading.leadingAnchor.constraint(equalTo: versionLabel.leadingAnchor),
            heading.trailingAnchor.constraint(equalTo: versionLabel.trailingAnchor),
            heading.topAnchor.constraint(equalTo: versionLabel.bottomAnchor, constant: 8),
            bar.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            bar.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20),
            bar.topAnchor.constraint(equalTo: icon.bottomAnchor, constant: 20),
            verificationBar.leadingAnchor.constraint(equalTo: bar.leadingAnchor),
            verificationBar.trailingAnchor.constraint(equalTo: bar.trailingAnchor),
            verificationBar.topAnchor.constraint(equalTo: bar.topAnchor),
            verificationBar.heightAnchor.constraint(equalTo: bar.heightAnchor),
            detail.leadingAnchor.constraint(equalTo: bar.leadingAnchor),
            detail.trailingAnchor.constraint(equalTo: bar.trailingAnchor),
            detail.topAnchor.constraint(equalTo: bar.bottomAnchor, constant: 10)
        ])
        update(progress)
    }

    func show() { panel.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true) }
    func close() { verificationBar.stopAnimation(nil); panel.orderOut(nil) }
    func update(_ value: GooseUpdateProgress) {
        guard value.follows(progress) else { return }
        progress = value
        heading.stringValue = value.title
        detail.stringValue = value.detail
        if let fraction = value.fraction {
            verificationBar.stopAnimation(nil)
            verificationBar.isHidden = true
            bar.isHidden = false
            bar.doubleValue = fraction
        } else {
            bar.isHidden = true
            verificationBar.isHidden = false
            verificationBar.startAnimation(nil)
        }
        bar.toolTip = value.detail
    }
}

private struct GithubGooseRelease: Decodable {
    struct Asset: Decodable {
        let name: String
        let size: Int64
    }
    let tag_name: String
    let draft: Bool
    let prerelease: Bool
    let assets: [Asset]
}

private final class GooseReleaseRedirects: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    static func allowed(_ url: URL?) -> Bool {
        guard let url, url.scheme == "https", url.user == nil, url.password == nil,
              url.port == nil || url.port == 443,
              let host = url.host?.lowercased() else { return false }
        return ["api.github.com", "github.com", "release-assets.githubusercontent.com",
                "objects.githubusercontent.com"].contains(host)
    }
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(Self.allowed(request.url) ? request : nil)
    }
}

private final class GooseReleaseNetwork: @unchecked Sendable {
    static let repositoryURL = URL(string:"https://github.com/FoXonWave/Yet-Another-Goose")!
    private let session: URLSession
    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 180
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.httpShouldSetCookies = false
        session = URLSession(configuration: configuration, delegate: GooseReleaseRedirects(), delegateQueue: nil)
    }
    deinit { session.invalidateAndCancel() }
    private func request(_ url: URL) -> URLRequest {
        var request = URLRequest(url: url)
        request.setValue("Yet-Another-Goose-Updater/1", forHTTPHeaderField: "User-Agent")
        if url.host == "api.github.com" {
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        }
        return request
    }
    private func stream(_ url: URL, maximum: Int64) async throws -> (URLSession.AsyncBytes, HTTPURLResponse) {
        guard GooseReleaseRedirects.allowed(url) else { throw GooseUpdateError.badResponse }
        let (bytes, response) = try await session.bytes(for: request(url))
        guard let http = response as? HTTPURLResponse,
              GooseReleaseRedirects.allowed(http.url), http.statusCode == 200 else {
            throw GooseUpdateError.badResponse
        }
        if response.expectedContentLength > maximum { throw GooseUpdateError.tooLarge }
        return (bytes, http)
    }
    private func data(_ url: URL, maximum: Int) async throws -> Data {
        let (stream, _) = try await stream(url, maximum: Int64(maximum))
        var out = Data()
        for try await byte in stream {
            guard out.count < maximum else { throw GooseUpdateError.tooLarge }
            out.append(byte)
        }
        return out
    }
    private func assetURL(tag: String, name: String) -> URL {
        Self.repositoryURL.appendingPathComponent("releases/download")
            .appendingPathComponent(tag).appendingPathComponent(name)
    }
    enum Lookup:Sendable {
        case upToDate
        case skipped(GooseUpdateVersion)
        case available(GooseUpdateVersion,GooseUpdateManifest)
    }
    /// A latest release can be absent (empty repository). Never fall back to an unsigned download.
    /// A skipped version is not an update candidate and its assets need not be fetched.
    func latest(after current: GooseUpdateVersion,skipping:String?) async throws -> Lookup {
        let endpoint = URL(string: "https://api.github.com/repos/FoXonWave/Yet-Another-Goose/releases/latest")!
        let (releaseBytes, rawResponse) = try await session.bytes(for: request(endpoint))
        guard let response = rawResponse as? HTTPURLResponse, GooseReleaseRedirects.allowed(response.url)
        else { throw GooseUpdateError.badResponse }
        if response.statusCode == 404 { return .upToDate }
        guard response.statusCode == 200, response.expectedContentLength <= 256*1024 else { throw GooseUpdateError.badResponse }
        var body=Data()
        for try await byte in releaseBytes {
            guard body.count < 256*1024 else { throw GooseUpdateError.tooLarge }
            body.append(byte)
        }
        let release = try JSONDecoder().decode(GithubGooseRelease.self, from: body)
        guard !release.draft, !release.prerelease,
              let version = GooseUpdateVersion(release.tag_name, allowTag: true),
              release.tag_name == "v" + version.description else { throw GooseUpdateError.invalidRelease }
        guard version > current else { return .upToDate }
        if GooseUpdateCheckPolicy.isSkipped(version,stored:skipping) {return .skipped(version)}
        let manifestName = "update-manifest.json"
        let signatureName = "update-manifest.sig"
        let packageName = GooseUpdateManifest.assetName(for: version)
        func exact(_ name: String) -> GithubGooseRelease.Asset? {
            let entries = release.assets.filter { $0.name == name }
            return entries.count == 1 ? entries.first : nil
        }
        guard let manifestAsset = exact(manifestName), manifestAsset.size > 0, manifestAsset.size <= 16 * 1024,
              let signatureAsset = exact(signatureName), signatureAsset.size > 0, signatureAsset.size <= 512,
              let package = exact(packageName), package.size > 0, package.size <= GooseUpdateManifest.maximumPackageBytes
        else { throw GooseUpdateError.invalidRelease }
        let manifestData = try await data(assetURL(tag:release.tag_name,name:manifestName),maximum:16*1024)
        let signatureData = try await data(assetURL(tag:release.tag_name,name:signatureName),maximum:512)
        let manifest = try GooseUpdateManifest.verify(bytes: manifestData, signature: signatureData, version: version)
        guard Int64(manifestData.count) == manifestAsset.size,
              Int64(signatureData.count) == signatureAsset.size,
              manifest.size == package.size else { throw GooseUpdateError.invalidManifest }
        return .available(version, manifest)
    }
    func download(_ manifest: GooseUpdateManifest,
                  progress: @escaping @MainActor @Sendable (GooseUpdateProgress) -> Void = { _ in }) async throws -> URL {
        let fm = FileManager.default
        let directory = fm.temporaryDirectory.appendingPathComponent("YAG-Update-\(UUID().uuidString)", isDirectory:true)
        try fm.createDirectory(at: directory, withIntermediateDirectories: false, attributes:[.posixPermissions:0o700])
        let file = directory.appendingPathComponent(manifest.asset)
        do {
            guard fm.createFile(atPath:file.path,contents:nil,attributes:[.posixPermissions:0o600])
            else { throw GooseUpdateError.badResponse }
            let out = try FileHandle(forWritingTo:file)
            defer { try? out.close() }
            let (bytes, _) = try await stream(assetURL(tag:"v"+manifest.version,name:manifest.asset),maximum:manifest.size)
            var buffer = Data()
            buffer.reserveCapacity(64*1024)
            var count: Int64 = 0
            var lastReport = ProcessInfo.processInfo.systemUptime
            await progress(.downloading(received: 0, total: manifest.size))
            for try await byte in bytes {
                count += 1
                guard count <= manifest.size else { throw GooseUpdateError.integrityMismatch }
                buffer.append(byte)
                if buffer.count >= 64*1024 {
                    try out.write(contentsOf:buffer)
                    buffer.removeAll(keepingCapacity:true)
                    let now = ProcessInfo.processInfo.systemUptime
                    if now - lastReport >= 0.1 {
                        await progress(.downloading(received: count, total: manifest.size))
                        lastReport = now
                    }
                }
            }
            await progress(.downloading(received: count, total: manifest.size))
            if !buffer.isEmpty { try out.write(contentsOf:buffer) }
            try out.synchronize()
            await progress(.verifyingDownload)
            try manifest.verifyFile(file)
            return file
        } catch {
            try? fm.removeItem(at: directory)
            throw error
        }
    }
}

enum GooseUpdateInstaller {
    private static func bundleInfo(_ app:URL) throws -> [String:Any] {
        let file=app.appendingPathComponent("Contents/Info.plist")
        guard let dict=try PropertyListSerialization.propertyList(from:Data(contentsOf:file),format:nil) as? [String:Any]
        else { throw GooseUpdateError.invalidManifest }
        return dict
    }
    private static func run(_ executable:String, _ args:[String]) throws {
        let process=Process()
        process.executableURL=URL(fileURLWithPath:executable)
        process.arguments=args
        process.standardOutput=FileHandle.nullDevice
        process.standardError=FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus==0 else {
            throw GooseUpdateError.installerFailed("Не удалось завершить установку автоматически. Можно открыть проверенный DMG.")
        }
    }
    private static func verifyBundle(_ app:URL, version:String) throws {
        let metadata=try bundleInfo(app)
        guard metadata["CFBundleIdentifier"] as? String == GooseUpdateManifest.bundleID,
              metadata["CFBundleShortVersionString"] as? String == version,
              let executable=metadata["CFBundleExecutable"] as? String,
              !executable.isEmpty,!executable.contains("/"), executable != ".", executable != "..",
              FileManager.default.isExecutableFile(atPath:app.appendingPathComponent("Contents/MacOS").appendingPathComponent(executable).path)
        else { throw GooseUpdateError.invalidManifest }
        try run("/usr/bin/codesign",["--verify","--deep","--strict",app.path])
    }
    static func allowedDestination(_ app:URL, home:URL = FileManager.default.homeDirectoryForCurrentUser)->Bool {
        let canonical=app.standardizedFileURL
        let parent=canonical.deletingLastPathComponent().path
        let homeApplications=home.appendingPathComponent("Applications",isDirectory:true).standardizedFileURL.path
        return canonical.pathExtension == "app" &&
               (parent == "/Applications" || parent == homeApplications) &&
               canonical.resolvingSymlinksInPath().path == canonical.path
    }
    /// A sibling staging bundle is validated before an atomic Darwin rename/swap.
    /// The existing app is never deleted unless the validated replacement is in place.
    /// No binary from a DMG is executed during installation.
    static func install(_ dmg:URL, manifest:GooseUpdateManifest, destination:URL, oldVersion:String,
                        progress: (GooseUpdateProgress.InstallStep) -> Void = { _ in }) throws -> URL {
        progress(.preflight)
        let fm=FileManager.default
        let dest=destination.standardizedFileURL
        guard let previousVersion=GooseUpdateVersion(oldVersion),
              let targetVersion=GooseUpdateVersion(manifest.version), targetVersion>previousVersion
        else {throw GooseUpdateError.invalidManifest}
        guard allowedDestination(dest) else { throw GooseUpdateError.unsupportedInstallLocation }
        let info=try bundleInfo(dest)
        guard info["CFBundleIdentifier"] as? String == GooseUpdateManifest.bundleID,
              info["CFBundleShortVersionString"] as? String == oldVersion else { throw GooseUpdateError.alteredInstallation }
        guard fm.isWritableFile(atPath:dest.deletingLastPathComponent().path) else {
            throw GooseUpdateError.installerFailed("Нет доступа на запись в Applications. Открой проверенный DMG для установки вручную.")
        }
        try manifest.verifyFile(dmg)
        progress(.mount)
        let work=fm.temporaryDirectory.appendingPathComponent("YAG-Mount-\(UUID().uuidString)",isDirectory:true)
        try fm.createDirectory(at:work,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        var mounted=false
        defer {
            if mounted {
                // Only detach the private mount created by this updater; never eject any other volume.
                if (try? run("/usr/bin/hdiutil",["detach",work.path,"-quiet"])) != nil { try? fm.removeItem(at:work) }
            } else { try? fm.removeItem(at:work) }
        }
        try run("/usr/bin/hdiutil",["attach",dmg.path,"-readonly","-nobrowse","-noautoopen","-mountpoint",work.path,"-quiet"])
        mounted=true
        let source=work.appendingPathComponent("Yet Another Goose.app",isDirectory:true)
        guard source.resolvingSymlinksInPath().deletingLastPathComponent().path == work.resolvingSymlinksInPath().path
        else {throw GooseUpdateError.invalidManifest}
        progress(.verifySource)
        try verifyBundle(source,version:manifest.version)
        let stage=dest.deletingLastPathComponent().appendingPathComponent(".YAG-update-\(UUID().uuidString).app",isDirectory:true)
        var swapped=false
        defer { if !swapped {try? fm.removeItem(at:stage)} }
        progress(.stage)
        try run("/usr/bin/ditto",[source.path,stage.path])
        progress(.verifyStage)
        try verifyBundle(stage,version:manifest.version)
        // Recheck after staging in case another instance updated or moved the application.
        let current=try bundleInfo(dest)
        guard current["CFBundleIdentifier"] as? String == GooseUpdateManifest.bundleID,
              current["CFBundleShortVersionString"] as? String == oldVersion else {throw GooseUpdateError.alteredInstallation}
        progress(.replace)
        let result=stage.path.withCString { a in dest.path.withCString { b in renamex_np(a,b,UInt32(RENAME_SWAP)) } }
        guard result == 0 else {throw GooseUpdateError.installerFailed("Не удалось безопасно заменить приложение. Можно установить обновление из проверенного DMG.")}
        swapped=true
        progress(.verifyInstalled)
        do { try verifyBundle(dest,version:manifest.version) }
        catch {
            let rollback=stage.path.withCString { a in dest.path.withCString { b in renamex_np(a,b,UInt32(RENAME_SWAP)) } }
            if rollback == 0 {swapped=false}
            throw GooseUpdateError.installerFailed("Проверка установленной копии не прошла. Старая версия сохранена.")
        }
        // The swap put the old version in the uniquely named staging path.
        // Retain it unchanged until relaunch scheduling succeeds.
        return stage
    }
}

@MainActor
final class GooseUpdater {
    static let shared=GooseUpdater()
    private let prefs=UserDefaults.standard
    private let network=GooseReleaseNetwork()
    private var timer: Timer?
    private var checkTask: Task<Void,Never>?
    private var busy=false
    private var progressWindow: GooseUpdateProgressWindow?
    private func closeProgress() {
        progressWindow?.close()
        progressWindow = nil
        isPresentingAlert = false
    }
    private(set) var statusText="Обновления ещё не проверялись"
    var beforeAlert: (() -> Void)?
    var beforeInstall: ((String,URL) -> Void)?
    var installFailed: (() -> Void)?
    private(set) var isInstalling=false
    private(set) var isPresentingAlert=false
    private init() {}

    /// Call once from the app delegate. No download/installation happens without a user's click.
    func start() {
        guard timer == nil else {return}
        let every=GooseUpdateCheckPolicy.interval
        timer=Timer.scheduledTimer(withTimeInterval:every,repeats:true){ [weak self] _ in
            Task{@MainActor in self?.check(manual:false)}
        }
        timer?.tolerance=60
        Task{@MainActor [weak self] in
            try? await Task.sleep(for:.seconds(15))
            guard self?.timer != nil else{return}
            self?.check(manual:false)
        }
    }
    func stop(){timer?.invalidate();timer=nil;checkTask?.cancel();checkTask=nil}
    func checkNow(){check(manual:true)}
    private func alert(_ title:String,_ description:String,buttons:[String]=["Хорошо"],style:NSAlert.Style = .informational)->NSApplication.ModalResponse {
        beforeAlert?() // release an active cursor grab before displaying native UI
        isPresentingAlert=true
        defer {isPresentingAlert=false}
        let alert=NSAlert()
        alert.alertStyle=style
        alert.messageText=title
        alert.informativeText=description
        alert.icon=NSApp.applicationIconImage
        for button in buttons {alert.addButton(withTitle:button)}
        NSApp.activate(ignoringOtherApps:true)
        return alert.runModal()
    }
    private func check(manual:Bool){
        if busy {
            if manual, let progressWindow { progressWindow.show(); return }
            if manual { _=alert("Гусь уже проверяет обновление","Подожди совсем чуть-чуть.") }
            return
        }
        guard let raw=Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String,
              let current=GooseUpdateVersion(raw) else {
            statusText="Версия приложения не распознана";if manual {_=alert(statusText,"Обновление отменено.")};return
        }
        busy=true;statusText="Проверяю обновления…"
        let skip=prefs.string(forKey:"gooseSkippedUpdate")
        checkTask=Task{@MainActor [weak self] in
            guard let self else{return}
            defer {self.closeProgress();self.busy=false;self.checkTask=nil}
            var acceptedUpdate = false
            do {
                let lookup=try await self.network.latest(after:current,skipping:skip)
                if Task.isCancelled {return}
                let version:GooseUpdateVersion,manifest:GooseUpdateManifest
                switch lookup {
                case .upToDate:
                    self.statusText="Установлена актуальная версия \(current)"
                    if manual {_=self.alert("Гусь в порядке!",self.statusText)}
                    return
                case .skipped(let skipped):
                    self.statusText="Версия \(skipped) пропущена"
                    return
                case .available(let v,let m):
                    version=v;manifest=m
                }
                self.statusText="Доступна версия \(version)"
                let result=self.alert("Га-га! Есть обновление","Yet Another Goose \(version) готов к установке. Сейчас у тебя \(current). Загрузить подписанный пакет и установить?",
                                      buttons:["Улучшить гуся","Позже","Пропустить версию"])
                if result == .alertThirdButtonReturn {
                    self.prefs.set(version.description,forKey:"gooseSkippedUpdate")
                    self.statusText="Версия \(version) пропущена";return
                }
                guard result == .alertFirstButtonReturn else {return}
                acceptedUpdate = true
                self.beforeAlert?()
                self.isPresentingAlert = true
                let window = GooseUpdateProgressWindow(version: version.description, size: manifest.size)
                self.progressWindow = window
                window.show()
                self.statusText="Загружаю подписанный пакет…"
                let dmg=try await self.network.download(manifest) { [weak window] update in
                    window?.update(update)
                }
                if Task.isCancelled {try? FileManager.default.removeItem(at:dmg.deletingLastPathComponent());return}
                let destination=Bundle.main.bundleURL
                self.statusText="Проверяю установку…"
                self.isInstalling=true
                self.beforeInstall?(version.description,destination)
                do {
                    window.update(.installing(.preflight))
                    let backup=try await Task.detached(priority:.utility){ [window] in
                        try GooseUpdateInstaller.install(dmg,manifest:manifest,destination:destination,oldVersion:current.description) { step in
                            DispatchQueue.main.async { [weak window] in window?.update(.installing(step)) }
                        }
                    }.value
                    window.update(.installing(.restart))
                    self.statusText="Установлена версия \(version)"
                    self.relaunch(destination:destination,backup:backup,dmg:dmg)
                    self.isInstalling=false
                } catch {
                    self.isInstalling=false;self.installFailed?()
                    self.closeProgress()
                    self.statusText="Версия \(version) загружена и проверена"
                    let answer=self.alert("Гусь принёс новый дом",error.localizedDescription+"\n\nПодписанный DMG проверен. Перетащи новую версию в Applications и запусти её.",buttons:["Открыть DMG","Позже"])
                    if answer == .alertFirstButtonReturn {
                        try manifest.verifyFile(dmg)
                        NSWorkspace.shared.open(dmg)
                    }
                }
            } catch {
                self.statusText=error.localizedDescription
                self.closeProgress()
                if (manual || acceptedUpdate) && !Task.isCancelled {_=self.alert("Не удалось обновиться",self.statusText,style:.warning)}
            }
        }
    }

    private func relaunch(destination:URL,backup:URL,dmg:URL) {
        let process=Process()
        guard let info=NSDictionary(contentsOf:destination.appendingPathComponent("Contents/Info.plist")) as? [String:Any],
              let binary=info["CFBundleExecutable"] as? String,
              !binary.contains("/") else{
            closeProgress()
            _=alert("Обновление установлено","Перезапусти гуся вручную.");return
        }
        process.executableURL=destination.appendingPathComponent("Contents/MacOS").appendingPathComponent(binary)
        process.arguments=["--goose-relaunch-after-update",String(ProcessInfo.processInfo.processIdentifier)]
        process.standardOutput=FileHandle.nullDevice
        process.standardError=FileHandle.nullDevice
        do {
            try process.run()
            // Old bundle remained available through the swap; a failed relaunch
            // scheduling attempt leaves it intact for recovery.
            try? FileManager.default.removeItem(at:backup)
            try? FileManager.default.removeItem(at:dmg.deletingLastPathComponent())
            // The verified swap and relaunch scheduling have completed. A
            // termination guard must now permit this intentional relaunch.
            isInstalling=false
            NSApp.terminate(nil)
        } catch {
            closeProgress()
            _=alert("Обновление установлено","Не получилось перезапустить автоматически. Закрой гуся и открой обновлённое приложение.")
        }
    }

    /// Call before constructing NSApplication. The just-installed executable
    /// waits for the original process to exit, then asks LaunchServices to open
    /// its own bundle, allowing the old global hotkey to be released first.
    static func handleRelaunchIfNeeded()->Bool {
        let arguments=CommandLine.arguments
        guard arguments.count>=2,arguments[1]=="--goose-relaunch-after-update" else{return false}
        guard arguments.count==3,let pid=Int32(arguments[2]),pid>1,
              pid != ProcessInfo.processInfo.processIdentifier,
              GooseUpdateInstaller.allowedDestination(Bundle.main.bundleURL) else{return true}
        for _ in 0..<100 {
            if kill(pid,0) != 0 && errno == ESRCH {
                let process=Process()
                process.executableURL=URL(fileURLWithPath:"/usr/bin/open")
                process.arguments=["-n",Bundle.main.bundleURL.path]
                do {try process.run();process.waitUntilExit()} catch {}
                return true
            }
            Thread.sleep(forTimeInterval:0.15)
        }
        return true
    }
}
