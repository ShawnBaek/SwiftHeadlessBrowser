import Foundation

/// The JavaScript that decides when a page is ready and reads it.
enum PageScript {
    /// Runs before the page's own scripts, for the things that differ when nobody is looking:
    /// - Dialogs are dismissed. On iOS, one that isn't on screen would stop the page for good.
    /// - `requestAnimationFrame` keeps going. WebKit pauses it in a page that isn't on screen.
    /// - Requests are counted, because WebKit doesn't report them.
    static let setup = """
        (() => {
            window.alert = () => {};
            window.confirm = () => false;
            window.prompt = () => null;

            if (document.hidden) {
                window.requestAnimationFrame = callback => setTimeout(() => callback(performance.now()), 16);
                window.cancelAnimationFrame = id => clearTimeout(id);
            }

            const state = { pending: 0, lastChange: performance.now() };
            Object.defineProperty(window, '__headlessRequests', { value: state });
            const change = by => { state.pending += by; state.lastChange = performance.now(); };

            const fetch = window.fetch;
            window.fetch = function (...args) {
                change(1);
                const result = fetch.apply(this, args);
                result.then(() => change(-1), () => change(-1));
                return result;
            };
            const send = XMLHttpRequest.prototype.send;
            XMLHttpRequest.prototype.send = function (...args) {
                change(1);
                this.addEventListener('loadend', () => change(-1), { once: true });
                try {
                    return send.apply(this, args);
                } catch (error) {
                    change(-1);
                    throw error;
                }
            };
        })();
        """

    static let invalidSelector = "invalid-selector"

    /// Evaluates to the page's HTML once it is ready, an empty string before that,
    /// or ``invalidSelector``. Checking and reading in one step means that the page
    /// can't change in between.
    static func htmlWhenReady(_ condition: WaitCondition) -> String {
        let isReady =
            switch condition {
            case .domContentLoaded:
                "document.readyState !== 'loading'"
            case .load:
                "document.readyState === 'complete'"
            case .networkIdle:
                """
                document.readyState === 'complete' && (requests =>
                    requests.pending <= 0
                    && performance.now() - Math.max(requests.lastChange,
                        performance.getEntriesByType('navigation')[0]?.loadEventEnd ?? 0) >= 500
                )(window.__headlessRequests ?? { pending: 0, lastChange: 0 })
                """
            case .selector(let selector):
                "document.querySelector(\(literal(selector))) !== null"
            case .script(let expression):
                "(0, eval)(\(literal(expression)))"
            }
        return """
            (() => {
                try {
                    if (!(\(isReady))) return '';
                } catch (error) {
                    return error instanceof DOMException && error.name === 'SyntaxError' ? '\(invalidSelector)' : '';
                }
                return \(html);
            })()
            """
    }

    static let html = """
        ((document.doctype ? new XMLSerializer().serializeToString(document.doctype) : '')
            + (document.documentElement?.outerHTML ?? ''))
        """

    private static func literal(_ string: String) -> String {
        // Encoding a string can't fail.
        String(decoding: try! JSONEncoder().encode(string), as: UTF8.self)
    }
}
