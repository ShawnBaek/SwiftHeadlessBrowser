import Foundation
import SwiftSoup

/// A loaded page. Safe to share between tasks.
public final class HTMLPage: Sendable {
    /// The final URL, after redirects. Relative links are resolved against it.
    public let url: URL
    public let statusCode: Int
    /// The document's HTML after its scripts ran.
    public let html: String
    let document: ParsedDocument

    public init(response: PageResponse) throws {
        url = response.url
        statusCode = response.statusCode
        html = response.html
        document = try ParsedDocument(html: response.html, url: response.url)
    }

    public var title: String {
        document.read { (try? $0.title()) ?? "" }
    }

    /// The elements that match a CSS selector, in document order. Empty when none match.
    public func select(_ selector: String) throws -> [HTMLElement] {
        try document.select(selector) { $0 }
    }
}

/// An element of an ``HTMLPage``. Safe to share between tasks.
public class HTMLElement: @unchecked Sendable {
    // Only touched inside `document.read`.
    private let node: Element
    private let document: ParsedDocument

    required init(node: Element, document: ParsedDocument) {
        self.node = node
        self.document = document
    }

    /// The text of the element and its descendants, with whitespace collapsed.
    public var text: String {
        document.read { _ in (try? node.text()) ?? "" }
    }

    public var outerHTML: String {
        document.read { _ in (try? node.outerHtml()) ?? "" }
    }

    /// The attribute's value, or `nil` when the element doesn't have it.
    public func attribute(_ name: String) -> String? {
        document.read { _ in node.hasAttr(name) ? try? node.attr(name) : nil }
    }

    /// An attribute such as `href` or `src` as an absolute URL.
    public func url(_ name: String) -> URL? {
        guard let value = attribute(name) else { return nil }
        return URL(string: value.trimmingCharacters(in: .whitespacesAndNewlines), relativeTo: document.url)?.absoluteURL
    }

    /// The descendants that match a CSS selector, in document order.
    public func select(_ selector: String) throws -> [HTMLElement] {
        let node = self.node
        return try document.select(selector) { _ in node }.filter { $0.node !== node }
    }
}

/// SwiftSoup's tree fills caches while it is read, so every access goes through a lock.
final class ParsedDocument: @unchecked Sendable {
    let url: URL
    private let document: Document
    private let lock = NSLock()

    init(html: String, url: URL) throws {
        self.url = url
        self.document = try SwiftSoup.parse(html, url.absoluteString)
    }

    func read<T>(_ body: (Document) throws -> T) rethrows -> T {
        lock.lock()
        defer { lock.unlock() }
        return try body(document)
    }

    func select<T: HTMLElement>(_ selector: String, in root: (Document) -> Element) throws -> [T] {
        try read { document in
            do {
                return try root(document).select(selector).array().map { T(node: $0, document: self) }
            } catch {
                throw BrowserError.invalidSelector(selector)
            }
        }
    }
}
