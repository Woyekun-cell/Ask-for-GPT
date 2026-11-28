import AppKit
import Darwin
import Foundation
import Security

enum PinnedAppUpdateInstaller {
    private static let appName = "Ask for GPT.app"
    private static let bundleID = "local.askgpt.reader"
    private static let updateArgument = "--askgpt-apply-update"
    private static let stagePrefix = ".askgpt-update-"

    static func prepare(diskImage: URL, version: String) throws -> URL {
        let installed = try installedBundle()
        try requireNewer(version, than: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String)
        let files = FileManager.default
        let image = diskImage.standardizedFileURL
        guard image.isFileURL, image == image.resolvingSymlinksInPath(),
              try image.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
            throw Failure.package
        }
        let stageRoot = installed.deletingLastPathComponent()
            .appendingPathComponent(stagePrefix + UUID().uuidString, isDirectory: true)
        let staged = stageRoot.appendingPathComponent(appName, isDirectory: true)
        let mount = files.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent(stagePrefix + UUID().uuidString, isDirectory: true)
        try files.createDirectory(at: stageRoot, withIntermediateDirectories: false,
                                  attributes: [.posixPermissions: 0o700])
        var prepared = false
        defer {
            if !prepared { try? files.removeItem(at: stageRoot) }
        }
        try files.createDirectory(at: mount, withIntermediateDirectories: false,
                                  attributes: [.posixPermissions: 0o700])
        var mounted = false
        defer {
            if mounted { _ = try? run("/usr/bin/hdiutil", ["detach", mount.path], timeout: 20) }
            // Never recursively delete a mount point if detaching failed.
            _ = rmdir(mount.path)
        }
        mounted = true
        guard try run("/usr/bin/hdiutil", ["attach", "-readonly", "-nobrowse", "-noautoopen",
                                           "-mountpoint", mount.path, image.path], timeout: 120) else {
            throw Failure.package
        }
        let candidate = mount.appendingPathComponent(appName, isDirectory: true)
        try verify(candidate, version: version, against: installed)
        try files.copyItem(at: candidate, to: staged)
        try verify(staged, version: version, against: installed)
        prepared = true
        return staged
    }

    static func handOff(stage: URL, version: String) throws {
        let installed = try installedBundle()
        try requireNewer(version, than: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String)
        try validateStage(stage, beside: installed)
        guard let executable = Bundle.main.executableURL else { throw Failure.location }
        let child = Process()
        let signal = Pipe()
        child.executableURL = executable
        child.arguments = [updateArgument, String(getpid()), stage.path, version]
        child.standardInput = FileHandle.nullDevice
        child.standardOutput = signal
        child.standardError = FileHandle.nullDevice
        do {
            try child.run()
            try signal.fileHandleForWriting.close()
            var descriptor = pollfd(fd: signal.fileHandleForReading.fileDescriptor, events: Int16(POLLIN), revents: 0)
            guard poll(&descriptor, 1, 3_000) == 1, descriptor.revents & Int16(POLLIN) != 0,
                  try signal.fileHandleForReading.read(upToCount: 1) == Data([1]) else {
                throw Failure.handoff
            }
        } catch {
            if child.isRunning { child.terminate() }
            try? FileManager.default.removeItem(at: stage.deletingLastPathComponent())
            throw Failure.handoff
        }
    }

    static func discard(stage: URL) {
        guard let installed = try? installedBundle(),
              (try? validateStage(stage, beside: installed)) != nil else { return }
        try? FileManager.default.removeItem(at: stage.deletingLastPathComponent())
    }

    // This runs before NSApplication setup, in a subprocess of the installed app.
    static func applyIfRequested() -> Bool {
        let arguments = CommandLine.arguments
        guard arguments.dropFirst().first == updateArgument else { return false }
        do {
            guard arguments.count == 5, let parent = pid_t(arguments[2]), parent > 1, getppid() == parent else {
                throw Failure.handoff
            }
            let installed = try installedBundle()
            guard let running = NSRunningApplication(processIdentifier: parent),
                  running.bundleIdentifier == bundleID, running.bundleURL?.standardizedFileURL == installed,
                  running.executableURL?.standardizedFileURL == Bundle.main.executableURL?.standardizedFileURL else {
                throw Failure.handoff
            }
            let staged = URL(fileURLWithPath: arguments[3], isDirectory: true)
            let version = arguments[4]
            try validateStage(staged, beside: installed)
            try requireNewer(version, than: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String)
            try FileHandle.standardOutput.write(contentsOf: Data([1]))
            try apply(staged: staged, version: version, installed: installed, parent: parent)
        } catch {
            NSLog("Ask for GPT update did not finish: %@", error.localizedDescription)
        }
        return true
    }

    private static func apply(staged: URL, version: String, installed: URL, parent: pid_t) throws {
        let stageRoot = staged.deletingLastPathComponent()
        var retainStage = false
        defer {
            if !retainStage { try? FileManager.default.removeItem(at: stageRoot) }
        }
        guard wait(seconds: 30, until: { getppid() != parent }) else { throw Failure.handoff }
        let lock = open(installed.deletingLastPathComponent().path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
        guard lock >= 0 else {
            _ = try? launch(installed)
            throw Failure.swap
        }
        defer { close(lock) }
        guard flock(lock, LOCK_EX | LOCK_NB) == 0 else { throw Failure.swap }
        do {
            guard running(at: installed) == nil else { throw Failure.handoff }
            try validateStage(staged, beside: installed)
            // Bundle objects may cache the old plist across a preceding install.
            let data = try Data(contentsOf: installed.appendingPathComponent("Contents/Info.plist"))
            let info = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
            try requireNewer(version, than: info?["CFBundleVersion"] as? String)
            try verify(staged, version: version, against: installed)
            try swap(staged, installed)
            retainStage = true
            guard try launch(installed),
                  wait(seconds: 15, until: { running(at: installed)?.isFinishedLaunching == true }) else {
                throw Failure.launch
            }
            retainStage = false
        } catch {
            // Keep the prior bundle available if LaunchServices started an app we cannot confirm ready.
            guard running(at: installed) == nil else { throw error }
            if retainStage {
                try swap(staged, installed)
                retainStage = false
            }
            _ = try? launch(installed)
            throw error
        }
    }

    private static func installedBundle() throws -> URL {
        let files = FileManager.default
        let installed = Bundle.main.bundleURL.standardizedFileURL
        let userApplications = files.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true)
        let standardApplications = URL(fileURLWithPath: "/Applications", isDirectory: true)
        let parent = installed.deletingLastPathComponent()
        guard Bundle.main.bundleIdentifier == bundleID, installed.lastPathComponent == appName,
              [standardApplications.path, userApplications.path].contains(parent.path),
              installed == installed.resolvingSymlinksInPath(), files.isWritableFile(atPath: parent.path) else {
            throw Failure.location
        }
        return installed
    }

    private static func validateStage(_ stage: URL, beside installed: URL) throws {
        let root = stage.deletingLastPathComponent()
        let name = root.lastPathComponent
        var attributes = stat()
        guard stage == stage.standardizedFileURL, stage == stage.resolvingSymlinksInPath(),
              stage.lastPathComponent == appName,
              root.deletingLastPathComponent().path == installed.deletingLastPathComponent().path,
              name.hasPrefix(stagePrefix), UUID(uuidString: String(name.dropFirst(stagePrefix.count))) != nil,
              lstat(root.path, &attributes) == 0, attributes.st_uid == geteuid(),
              attributes.st_mode & 0o7777 == 0o700, attributes.st_mode & S_IFMT == S_IFDIR else {
            throw Failure.handoff
        }
    }

    private static func requireNewer(_ version: String, than current: String?) throws {
        guard let current,
              let old = versionParts(current), let next = versionParts(version),
              old.lexicographicallyPrecedes(next) else { throw Failure.version }
    }

    private static func versionParts(_ value: String) -> [Int]? {
        guard value.range(of: "^[1-9][0-9]{0,3}(?:\\.[0-9]{1,2}){0,2}$", options: .regularExpression) != nil else {
            return nil
        }
        let parts = value.split(separator: ".").compactMap { Int($0) }
        return parts + Array(repeating: 0, count: 3 - parts.count)
    }

    private static func verify(_ candidate: URL, version: String, against installed: URL) throws {
        guard candidate == candidate.resolvingSymlinksInPath(), let next = Bundle(url: candidate),
              next.bundleIdentifier == bundleID,
              next.object(forInfoDictionaryKey: "CFBundleVersion") as? String == version,
              next.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String == version,
              next.executableArchitectures?.contains(NSNumber(value: CPU_TYPE_ARM64)) == true else {
            throw Failure.version
        }
        let currentCode = try staticCode(at: installed), nextCode = try staticCode(at: candidate)
        let flags = SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckNestedCode | kSecCSCheckAllArchitectures)
        var requirement: SecRequirement?
        guard SecStaticCodeCheckValidity(currentCode, flags, nil) == errSecSuccess,
              SecCodeCopyDesignatedRequirement(currentCode, [], &requirement) == errSecSuccess,
              let requirement, SecStaticCodeCheckValidity(nextCode, flags, requirement) == errSecSuccess,
              try leaf(of: currentCode) == leaf(of: nextCode) else {
            throw Failure.signature
        }
    }

    private static func staticCode(at url: URL) throws -> SecStaticCode {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code else {
            throw Failure.signature
        }
        return code
    }

    private static func leaf(of code: SecStaticCode) throws -> Data {
        var information: CFDictionary?
        guard SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &information) == errSecSuccess,
              let signer = (information as? [String: Any])?[kSecCodeInfoCertificates as String] as? [SecCertificate],
              let certificate = signer.first else { throw Failure.signature }
        return SecCertificateCopyData(certificate) as Data
    }

    private static func swap(_ staged: URL, _ installed: URL) throws {
        guard renameatx_np(AT_FDCWD, staged.path, AT_FDCWD, installed.path, UInt32(RENAME_SWAP)) == 0 else {
            throw Failure.swap
        }
    }

    private static func running(at installed: URL) -> NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .first { !$0.isTerminated && $0.bundleURL?.standardizedFileURL == installed }
    }

    private static func launch(_ installed: URL) throws -> Bool {
        try run("/usr/bin/open", ["-g", installed.path, "--args", "--background"], timeout: 10)
    }

    private static func wait(seconds: TimeInterval, until condition: () -> Bool) -> Bool {
        let deadline = ProcessInfo.processInfo.systemUptime + seconds
        repeat {
            if condition() { return true }
            Thread.sleep(forTimeInterval: 0.1)
        } while ProcessInfo.processInfo.systemUptime < deadline
        return condition()
    }

    private static func run(_ executable: String, _ arguments: [String], timeout: TimeInterval) throws -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        guard wait(seconds: timeout, until: { !process.isRunning }) else {
            process.terminate()
            throw Failure.timeout
        }
        return process.terminationStatus == 0
    }

    private enum Failure: LocalizedError {
        case location, package, version, signature, handoff, swap, launch, timeout

        var errorDescription: String? {
            switch self {
            case .location: return "Install Ask for GPT in a writable Applications folder to update it in place."
            case .package: return "The update disk image could not be opened."
            case .version: return "The update does not match this Mac or the requested version."
            case .signature: return "The update signature does not match this installation."
            case .handoff: return "The update could not wait for Ask for GPT to quit."
            case .swap: return "The update could not replace Ask for GPT."
            case .launch: return "The updated Ask for GPT could not be relaunched."
            case .timeout: return "The update took too long. Try again."
            }
        }
    }
}
