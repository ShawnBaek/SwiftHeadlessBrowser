import Foundation

// The 0.1 API, kept so that existing code still builds. It will be removed in 1.0.

extension HeadlessBrowser {
    #if canImport(WebKit) || canImport(WPEView)
    @available(*, deprecated, message: "Use HeadlessBrowser(). Pass a timeout to open(_:waitUntil:timeout:).")
    public static func create() async throws -> HeadlessBrowser {
        HeadlessBrowser()
    }
    #endif
}

extension HTMLPage {
    /// Lets `browser.open(url).execute()` keep working, now that `open` returns the page itself.
    @available(*, deprecated, message: "open(_:waitUntil:timeout:) returns the page. Remove execute().")
    public func execute() async throws -> HTMLPage {
        self
    }

    @available(*, deprecated, message: "Use select(_:) with a CSS selector.")
    public func findElements<T: HTMLElement>(_ searchType: SearchType<T>) -> Result<[T], ActionError> {
        let elements: [T]? = try? document.select(searchType.cssQuery()) { $0 }
        guard let elements, !elements.isEmpty else { return .failure(.notFound) }
        return .success(elements)
    }
}

extension HTMLElement {
    @available(*, deprecated, renamed: "attribute(_:)")
    public func objectForKey(_ key: String) -> String? {
        attribute(key)
    }

    static func tagName<T: HTMLElement>(for type: T.Type) -> String {
        type is HTMLLink.Type ? "a" : "*"
    }
}

/// An `<a>` element.
public final class HTMLLink: HTMLElement, @unchecked Sendable {
    public var href: String? { attribute("href") }
}

public enum ActionError: Error, Sendable, Equatable {
    case notFound
}

@available(*, deprecated, message: "Use HTMLPage.select(_:) with a CSS selector.")
public enum SearchType<T: HTMLElement>: Sendable {
    case id(String)
    case name(String)
    case text(String)
    case `class`(String)
    case attribute(String, String)
    case contains(String, String)
    case cssSelector(String)

    public func cssQuery() -> String {
        let tagName = HTMLElement.tagName(for: T.self)
        switch self {
        case .id(let value):        return "\(tagName)#\(value)"
        case .name(let value):      return "\(tagName)[name='\(value)']"
        case .text(let value):      return "\(tagName):containsOwn(\(value))"
        case .class(let className): return "\(tagName).\(className)"
        case .attribute(let k, let v): return "\(tagName)[\(k)='\(v)']"
        case .contains(let k, let v):  return "\(tagName)[\(k)*='\(v)']"
        case .cssSelector(let query):  return query
        }
    }
}
