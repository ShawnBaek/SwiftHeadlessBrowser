#if canImport(WPEView)
import Foundation
import Synchronization
import WPEView

/// WebKit's sandbox needs namespaces, which most containers don't allow. WebKit recognizes only
/// Podman's, and in any other it ends the whole process, so this decides before WebKit starts.
enum LinuxSandbox {
    case on
    /// Pages run without it.
    case off(reason: String)
    /// Pages can't run.
    case unavailable(reason: String)

    /// Decided once, because it holds for the whole process.
    static let status: LinuxSandbox = {
        let variable = "WEBKIT_DISABLE_SANDBOX_THIS_IS_DANGEROUS"
        if let value = ProcessInfo.processInfo.environment[variable], value != "0" {
            return .off(reason: "\(variable) is set")
        }
        guard let problem = wpe_copy_sandbox_problem() else { return .on }
        defer { free(problem) }
        let reason = String(cString: problem)
        guard isInContainer else { return .unavailable(reason: reason) }
        wpe_disable_sandbox()
        return .off(reason: reason)
    }()

    static func warnOnce(_ reason: String) {
        let isFirst = warned.withLock { warned in
            defer { warned = true }
            return !warned
        }
        guard isFirst else { return }
        let text = "SwiftHeadlessBrowser: pages run without WebKit's sandbox (\(reason)).\n"
        FileHandle.standardError.write(Data(text.utf8))
    }

    private static let warned = Mutex(false)

    /// Container runtimes hide parts of `/proc` by mounting over them, which is also what stops
    /// the sandbox. No ordinary system does, apart from `binfmt_misc`.
    private static var isInContainer: Bool {
        let mounts = (try? String(contentsOfFile: "/proc/self/mountinfo", encoding: .utf8)) ?? ""
        return mounts.split(separator: "\n").contains { line in
            let fields = line.split(separator: " ")
            return fields.count > 4 && fields[4].hasPrefix("/proc/") && fields[4] != "/proc/sys/fs/binfmt_misc"
        }
    }
}
#endif
