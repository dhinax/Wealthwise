import Foundation
import SwiftData

struct FeedSource: Hashable {
    let name: String
    let url: URL
}

struct FeedItem: Equatable {
    var title: String
    var link: String
    var summary: String
    var published: Date?
    var sourceName: String
}

protocol DataFetching {
    func fetch(_ url: URL) async throws -> Data
}

/// Plain GET of a public feed. No cookies, no credentials, no personal data in the request.
struct URLSessionFetcher: DataFetching {
    func fetch(_ url: URL) async throws -> Data {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.waitsForConnectivity = false
        let session = URLSession(configuration: config)
        var request = URLRequest(url: url)
        request.setValue("WealthWise-Personal-App/1.0 (RSS reader)", forHTTPHeaderField: "User-Agent")
        request.setValue("application/rss+xml, application/atom+xml, application/xml, text/xml", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { throw URLError(.badServerResponse) }
        return data
    }
}

enum FeedSources {
    /// Official public RSS feeds that were reachable when this app was written. Feed URLs can change;
    /// failures are handled gracefully and you can add your own feed in Settings.
    static func sources(country: String, customURL: String) -> [FeedSource] {
        var list: [FeedSource] = []
        if country == "IN" {
            if let u = URL(string: "https://www.rbi.org.in/pressreleases_rss.xml") { list.append(FeedSource(name: "Reserve Bank of India - Press Releases", url: u)) }
            if let u = URL(string: "https://www.sebi.gov.in/sebirss.xml") { list.append(FeedSource(name: "SEBI - Updates", url: u)) }
        }
        let trimmed = customURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.lowercased().hasPrefix("https://"), let u = URL(string: trimmed), let host = u.host {
            list.append(FeedSource(name: "Custom feed (\(host))", url: u))
        }
        return list
    }
}

enum FeedParser {
    static func parse(data: Data, sourceName: String) -> [FeedItem] {
        let delegate = Delegate(sourceName: sourceName)
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.shouldResolveExternalEntities = false
        parser.parse()
        return delegate.items
    }

    static func clean(_ html: String, limit: Int = 280) -> String {
        var s = html
        s = s.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        s = decodeEntities(s)
        s = s.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
        if s.count > limit { s = String(s.prefix(limit)) + "…" }
        return s
    }

    static func decodeEntities(_ text: String) -> String {
        var s = text
        let named = ["&nbsp;": " ", "&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&#39;": "'", "&apos;": "'"]
        for (k, v) in named { s = s.replacingOccurrences(of: k, with: v) }
        guard let regex = try? NSRegularExpression(pattern: "&#(\\d+);") else { return s }
        let ns = s as NSString
        var result = ""
        var last = 0
        for m in regex.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            result += ns.substring(with: NSRange(location: last, length: m.range.location - last))
            if let code = UInt32(ns.substring(with: m.range(at: 1))), let scalar = Unicode.Scalar(code) {
                result += String(Character(scalar))
            }
            last = m.range.location + m.range.length
        }
        result += ns.substring(from: last)
        return result
    }

    static func parseDate(_ text: String) -> Date? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let formats = ["EEE, dd MMM yyyy HH:mm:ss Z", "EEE, dd MMM yyyy HH:mm:ss", "dd MMM, yyyy Z", "dd MMM yyyy HH:mm:ss", "dd MMM yyyy"]
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        for format in formats {
            f.dateFormat = format
            if let d = f.date(from: t) { return d }
        }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]
        if let d = iso.date(from: t) { return d }
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return iso.date(from: t)
    }

    private final class Delegate: NSObject, XMLParserDelegate {
        let sourceName: String
        var items: [FeedItem] = []
        private var inItem = false
        private var buffer = ""
        private var title = "", link = "", summary = "", date = ""

        init(sourceName: String) { self.sourceName = sourceName }

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
            if elementName == "item" || elementName == "entry" {
                inItem = true
                title = ""; link = ""; summary = ""; date = ""
            }
            if inItem, elementName == "link", let href = attributeDict["href"], link.isEmpty { link = href }
            buffer = ""
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) { buffer += string }

        func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
            buffer += String(data: CDATABlock, encoding: .utf8) ?? ""
        }

        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
            guard inItem else { return }
            let value = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
            switch elementName {
            case "title": title = value
            case "link": if link.isEmpty { link = value }
            case "description", "summary", "content": if summary.isEmpty { summary = value }
            case "pubDate", "published", "updated", "dc:date": if date.isEmpty { date = value }
            case "item", "entry":
                inItem = false
                let cleanTitle = FeedParser.clean(title, limit: 200)
                if !cleanTitle.isEmpty, !link.isEmpty {
                    items.append(FeedItem(title: cleanTitle, link: link, summary: FeedParser.clean(summary),
                                          published: FeedParser.parseDate(date), sourceName: sourceName))
                }
            default: break
            }
            buffer = ""
        }
    }
}

enum Freshness {
    /// "Current" if fetched within the last 24 hours; otherwise clearly marked as older cached information.
    static func isCurrent(fetched: Date, now: Date = Date()) -> Bool {
        now.timeIntervalSince(fetched) < 24 * 3600
    }
}

enum KnowledgeRefreshResult: Equatable {
    case updated(Int)
    case offline
    case noSources
}

final class KnowledgeService {
    private let fetcher: DataFetching
    init(fetcher: DataFetching = URLSessionFetcher()) { self.fetcher = fetcher }

    /// Fetches public feeds and caches items locally. If every source fails (e.g. offline), cached items remain untouched.
    @MainActor
    func refresh(context: ModelContext, country: String, customURL: String, now: Date = Date()) async -> KnowledgeRefreshResult {
        let sources = FeedSources.sources(country: country, customURL: customURL)
        guard !sources.isEmpty else { return .noSources }
        var fetched: [FeedItem] = []
        for source in sources {
            do {
                let data = try await fetcher.fetch(source.url)
                fetched += FeedParser.parse(data: data, sourceName: source.name).prefix(25)
            } catch {
                Log.knowledge.info("A knowledge source could not be reached.")
            }
        }
        guard !fetched.isEmpty else { return .offline }
        let existing = (try? context.fetch(FetchDescriptor<KnowledgeItem>())) ?? []
        var byLink = Dictionary(existing.map { ($0.link, $0) }, uniquingKeysWith: { a, _ in a })
        for item in fetched {
            if let old = byLink[item.link] {
                old.fetchedDate = now
                old.title = item.title
                old.summary = item.summary
            } else {
                let new = KnowledgeItem(link: item.link, title: item.title, summary: item.summary,
                                        sourceName: item.sourceName, publishedDate: item.published, fetchedDate: now)
                context.insert(new)
                byLink[item.link] = new
            }
        }
        // Drop cached items that have not been seen for 90 days.
        for old in existing where now.timeIntervalSince(old.fetchedDate) > 90 * 86_400 { context.delete(old) }
        try? context.save()
        return .updated(fetched.count)
    }
}

struct EducationTopic: Identifiable {
    let title: String
    let symbol: String
    let body: String
    var id: String { title }
}

/// Works fully offline. Contains general educational text only: no live rates, prices or regulations.
enum EducationLibrary {
    static let topics: [EducationTopic] = [
        EducationTopic(title: "Personal finance basics", symbol: "book", body: "Track what comes in and what goes out, keep spending below income, build a cash buffer, then work on debt and long-term goals. Most progress comes from consistent small habits."),
        EducationTopic(title: "Savings strategies", symbol: "banknote", body: "Pay yourself first by moving a fixed share of income to savings as soon as it arrives. Automate it, review it quarterly, and raise it when income rises. Keep savings for near-term needs separate from long-term investments."),
        EducationTopic(title: "Budgeting", symbol: "chart.pie", body: "Base limits on your own history rather than guesses. Needs, wants and savings is a common starting framework, but the right split depends on your costs. Review budgets monthly and adjust realistically."),
        EducationTopic(title: "Emergency funds", symbol: "lifepreserver", body: "An emergency fund covers unexpected costs without debt. Many planners suggest three to six months of essential expenses, kept in a safe, easily accessible place."),
        EducationTopic(title: "Debt management", symbol: "creditcard", body: "List every debt with its interest rate and minimum payment. Pay the minimums, then direct extra money to the highest-interest debt (avalanche) or the smallest balance (snowball). Avoid new debt while repaying."),
        EducationTopic(title: "Investment fundamentals", symbol: "chart.line.uptrend.xyaxis", body: "Investing means accepting the risk of loss for the possibility of growth. Returns are never guaranteed. Diversify, invest for the long term, understand fees, and only invest money you will not need soon. Never borrow to invest."),
        EducationTopic(title: "Inflation", symbol: "arrow.up.right", body: "Inflation raises prices over time, so the same money buys less. Money that earns less than inflation loses purchasing power. Look up the current official inflation figure from your country's statistics authority."),
        EducationTopic(title: "Retirement planning", symbol: "figure.walk", body: "Estimate yearly spending in retirement, how long you may need it, and how much to set aside now. Start early, review regularly, and check official sources for your country's retirement accounts and rules."),
        EducationTopic(title: "Financial risk management", symbol: "shield", body: "Protect against large losses with adequate health and life insurance where appropriate, an emergency fund, and diversified savings. Avoid concentrating money in one asset, employer or lender.")
    ]
}
