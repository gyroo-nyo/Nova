import Foundation

/// "I want to watch X" without Stremio: opens the title on a site you pick once.
/// Either the site itself (a big streaming site's home page searches there; any other site,
/// DuckDuckGo jumps to the title's page on it) or a search link with `{title}` where the name goes.
public enum Watch {
    public static let key = "watchSite"
    /// The site you set, if any.
    public static var site: String? { UserDefaults.standard.string(forKey: key) }

    /// What you typed, as a usable link: "https://" added if missing; nil if it isn't a web link.
    public static func site(from typed: String) -> String? {
        var link = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !link.isEmpty else { return nil }
        if !link.lowercased().hasPrefix("http://"), !link.lowercased().hasPrefix("https://") { link = "https://" + link }
        guard let url = URL(string: link.replacingOccurrences(of: "{title}", with: "x")),
              ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
              let host = url.host(), host.contains("."), !host.hasPrefix("."), !host.hasSuffix(".") else { return nil }
        return link
    }

    /// Big streaming sites' own search pages, so their home page alone is enough.
    /// shortcut: a fixed list (these sites publish no search template to read), add sites as people use them.
    static let searches = [
        "hotstar.com": "https://www.hotstar.com/in/explore?search_query={title}",
        "netflix.com": "https://www.netflix.com/search?q={title}",
        "primevideo.com": "https://www.primevideo.com/search/?phrase={title}",
        "youtube.com": "https://www.youtube.com/results?search_query={title}",
        "tv.apple.com": "https://tv.apple.com/search?term={title}",
        "crunchyroll.com": "https://www.crunchyroll.com/search?q={title}",
    ]

    /// A known site's home page (any page on it) as its search link; anything else unchanged.
    static func searchable(_ site: String) -> String {
        guard !site.contains("{title}"), let host = URL(string: site)?.host()?.lowercased() else { return site }
        return searches.first { host == $0.key || host.hasSuffix("." + $0.key) }?.value ?? site
    }

    /// The page to open for a title.
    public static func url(for title: String, site: String) -> String? {
        let site = searchable(site)
        if site.contains("{title}") { return site.replacingOccurrences(of: "{title}", with: encode(title)) }
        guard let host = URL(string: site)?.host() else { return nil }
        return jump(host) + encode(title)
    }

    /// Only pages on your site (or the jump to it) may open.
    public static func allows(_ url: String, site: String?) -> Bool {
        guard let site = site.map(searchable) else { return false }
        if let range = site.range(of: "{title}") { return url.hasPrefix(String(site[..<range.lowerBound])) }
        guard let host = URL(string: site)?.host() else { return false }
        return url.hasPrefix(jump(host))
    }

    /// The catalog's name is what you said, just spelled right: same words, numbers too
    /// ("jujutsu kaisan" is Jujutsu Kaisen; "jujutsu kaisen" isn't Jujutsu Kaisen 0).
    public static func sameTitle(_ said: String, _ name: String) -> Bool {
        func tokens(_ s: String) -> Int { s.lowercased().split { !$0.isLetter && !$0.isNumber }.count }
        return tokens(said) == tokens(name) && Music.isWholeName(said, of: name)
    }

    public static func host(of site: String) -> String {
        (URL(string: site.replacingOccurrences(of: "{title}", with: "x"))?.host() ?? site).replacingOccurrences(of: "www.", with: "")
    }

    /// DuckDuckGo's "\" search opens the first result: here, the title's page on that site.
    static func jump(_ host: String) -> String { "https://duckduckgo.com/?q=" + encode("\\site:\(host) ") }

    static func encode(_ text: String) -> String {
        text.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-._~"))) ?? text
    }
}
