#if canImport(WPEView)
import Foundation
import WPEView

/// The thread that WebKit runs on. It starts with the first page.
@globalActor
actor WebKitActor {
    static let shared = WebKitActor()

    private final class Executor: SerialExecutor {
        init() {
            wpe_start()
        }

        func enqueue(_ job: consuming ExecutorJob) {
            let work = Work(job: UnownedJob(job), executor: asUnownedSerialExecutor())
            wpe_perform({ Unmanaged<Work>.fromOpaque($0).takeRetainedValue().run() }, Unmanaged.passRetained(work).toOpaque())
        }

        /// WebKit's callbacks arrive on its thread, but not as part of a Swift job.
        func checkIsolated() {
            precondition(wpe_is_webkit_thread(), "WebKit was used outside its thread")
        }
    }

    private final class Work {
        let job: UnownedJob
        let executor: UnownedSerialExecutor

        init(job: UnownedJob, executor: UnownedSerialExecutor) {
            self.job = job
            self.executor = executor
        }

        func run() {
            job.runSynchronously(on: executor)
        }
    }

    private let executor = Executor()

    nonisolated var unownedExecutor: UnownedSerialExecutor { executor.asUnownedSerialExecutor() }
}

@WebKitActor
final class WebView {
    var onEvent: ((WebViewEvent) -> Void)?
    /// `nil` once closed.
    private var view: OpaquePointer?
    private var events: Unmanaged<Events>?

    /// Carries WebKit's callbacks to the web view, in order.
    private final class Events: Sendable {
        let send: @Sendable (WebViewEvent) -> Void

        init(send: @escaping @Sendable (WebViewEvent) -> Void) {
            self.send = send
        }

        static func from(_ context: UnsafeMutableRawPointer) -> Events {
            Unmanaged<Events>.fromOpaque(context).takeUnretainedValue()
        }
    }

    private final class Completion: Sendable {
        let call: @WebKitActor @Sendable (String?) -> Void

        init(call: @escaping @WebKitActor @Sendable (String?) -> Void) {
            self.call = call
        }
    }

    init(applicationName: String?, setupScript: String) {
        let events = Unmanaged.passRetained(Events { [weak self] event in
            Task { @WebKitActor in self?.onEvent?(event) }
        })
        self.events = events
        let callbacks = WPEViewCallbacks(
            responded: { Events.from($0).send(.responded(statusCode: Int($1))) },
            committed: { Events.from($0).send(.committed) },
            failed: { Events.from($0).send(.failed(reason: String(cString: $1))) },
            crashed: { Events.from($0).send(.crashed) }
        )
        view = wpe_view_create(callbacks, events.toOpaque(), applicationName, setupScript)
    }

    var url: URL? {
        view.flatMap { wpe_view_url($0) }.flatMap { URL(string: String(cString: $0)) }
    }

    /// WPE has no timeout of its own. `PageLoad` closes the view when the time is up.
    func load(_ url: URL, timeout: Duration) {
        guard let view else { return }
        wpe_view_load(view, url.absoluteString)
    }

    /// Passes `nil` when the script fails or doesn't return a string.
    func evaluate(_ script: String, completion: @escaping @WebKitActor @Sendable (String?) -> Void) {
        guard let view else { return }
        let completion = Unmanaged.passRetained(Completion(call: completion))
        wpe_view_evaluate(view, script, { context, result in
            let completion = Unmanaged<Completion>.fromOpaque(context).takeRetainedValue()
            let result = result.map { String(cString: $0) }
            Task { @WebKitActor in completion.call(result) }
        }, completion.toOpaque())
    }

    func close() {
        onEvent = nil
        if let view { wpe_view_destroy(view) }
        view = nil
        events?.release()
        events = nil
    }
}
#endif
