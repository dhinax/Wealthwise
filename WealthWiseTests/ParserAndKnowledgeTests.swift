import XCTest
import SwiftData
@testable import WealthWise

final class ParserTests: XCTestCase {
    typealias T = TestSupport
    let now = TestSupport.date(2026, 3, 15)

    func testQuickEntryDinner() throws {
        let p = try XCTUnwrap(QuickEntryParser.parse("Spent 450 on dinner", now: now, calendar: T.calendar))
        XCTAssertEqual(p.amount, 450)
        XCTAssertEqual(p.kind, .expense)
        XCTAssertEqual(p.category, "Food and Restaurants")
        XCTAssertEqual(p.title, "Dinner")
        XCTAssertEqual(p.date, now)
    }

    func testQuickEntryIncomeAndYesterday() throws {
        let salary = try XCTUnwrap(QuickEntryParser.parse("Record my salary of 150000 rupees", now: now, calendar: T.calendar))
        XCTAssertEqual(salary.kind, .income)
        XCTAssertEqual(salary.category, "Monthly salary")
        XCTAssertEqual(salary.amount, 150_000)
        let uber = try XCTUnwrap(QuickEntryParser.parse("paid 1,200 for uber yesterday", now: now, calendar: T.calendar))
        XCTAssertEqual(uber.amount, 1200)
        XCTAssertEqual(uber.category, "Transportation")
        XCTAssertEqual(uber.date, T.calendar.date(byAdding: .day, value: -1, to: now))
    }

    func testQuickEntryWithoutAmountIsRejected() {
        XCTAssertNil(QuickEntryParser.parse("bought some groceries", now: now, calendar: T.calendar))
    }

    func testQuickEntryUnknownCategoryFallsBackToMiscellaneous() throws {
        let p = try XCTUnwrap(QuickEntryParser.parse("spent 99 on widgets", now: now, calendar: T.calendar))
        XCTAssertEqual(p.category, "Miscellaneous")
    }

    func testSmartSearchLastMonthFood() throws {
        let q = try XCTUnwrap(SmartSearch.parse("Show my food expenses from last month", now: now, calendar: T.calendar))
        XCTAssertEqual(q.category, "Food and Restaurants")
        XCTAssertEqual(q.rangeLabel, "last month")
        XCTAssertEqual(q.range?.lowerBound, T.date(2026, 2, 1, 0, 0))
    }

    func testSmartSearchTotalAndAnswer() throws {
        let q = try XCTUnwrap(SmartSearch.parse("How much did I spend on travel this year?", now: now, calendar: T.calendar))
        XCTAssertEqual(q.intent, .total)
        let entries = [T.entry(5000, 2026, 1, 5, .expense, "Travel"), T.entry(700, 2025, 12, 5, .expense, "Travel"), T.entry(100, 2026, 2, 1, .expense, "Fuel")]
        let text = SmartSearch.answer(q, entries: entries, currency: "INR")
        XCTAssertTrue(text.contains("5,000"), text)
        XCTAssertFalse(text.contains("5,700"), text)
    }

    func testSmartSearchHighestCategory() throws {
        let q = try XCTUnwrap(SmartSearch.parse("Which category has the highest spending?", now: now, calendar: T.calendar))
        XCTAssertEqual(q.intent, .topCategory)
        let text = SmartSearch.answer(q, entries: [T.entry(10, 2026, 3, 1, .expense, "Fuel"), T.entry(90, 2026, 3, 2, .expense, "Shopping")], currency: "INR")
        XCTAssertTrue(text.contains("Shopping"))
    }

    func testReceiptParsing() {
        let lines = ["Big Bazaar", "Date: 12/03/2025", "Milk 2.00", "Subtotal 120.00", "TOTAL 1,250.50"]
        let p = ReceiptParser.parse(lines: lines, now: now, calendar: T.calendar)
        XCTAssertEqual(p.amount, Decimal(string: "1250.5"))
        XCTAssertEqual(p.title, "Big Bazaar")
        XCTAssertEqual(p.category, "Groceries")
        XCTAssertEqual(p.kind, .expense)
    }

    func testReceiptWithNoNumbersLeavesAmountEmpty() {
        XCTAssertNil(ReceiptParser.parse(lines: ["Corner Cafe", "Thank you"], now: now, calendar: T.calendar).amount)
    }
}

final class KnowledgeTests: XCTestCase {
    struct FailingFetcher: DataFetching {
        func fetch(_ url: URL) async throws -> Data { throw URLError(.notConnectedToInternet) }
    }

    struct StaticFetcher: DataFetching {
        let data: Data
        func fetch(_ url: URL) async throws -> Data { data }
    }

    func testParsesRSSWithCDATAAndSEBIDates() {
        let xml = """
        <?xml version="1.0"?><rss version="2.0"><channel><title>Feed</title>
        <item><title><![CDATA[Repo auction &#8377;5 crore]]></title><description><![CDATA[<p>Rate <b>6.0</b>%</p>]]></description>
        <link>https://example.org/a</link><pubDate>Thu, 31 Dec 2026 11:25:00</pubDate></item>
        <item><title>SEBI circular</title><description>Plain text</description><link>https://example.org/b</link><pubDate>31 Dec, 2026 +0530</pubDate></item>
        </channel></rss>
        """
        let items = FeedParser.parse(data: Data(xml.utf8), sourceName: "Test")
        XCTAssertEqual(items.count, 2)
        XCTAssertEqual(items[0].title, "Repo auction ₹5 crore")
        XCTAssertEqual(items[0].summary, "Rate 6.0 %")
        XCTAssertNotNil(items[0].published)
        XCTAssertNotNil(items[1].published)
        XCTAssertEqual(items[1].sourceName, "Test")
    }

    func testFreshnessLabelling() {
        let now = Date()
        XCTAssertTrue(Freshness.isCurrent(fetched: now.addingTimeInterval(-3600), now: now))
        XCTAssertFalse(Freshness.isCurrent(fetched: now.addingTimeInterval(-3 * 86_400), now: now))
    }

    func testIndiaHasOfficialSourcesAndOtherCountriesHaveNone() {
        XCTAssertEqual(FeedSources.sources(country: "IN", customURL: "").count, 2)
        XCTAssertTrue(FeedSources.sources(country: "US", customURL: "").isEmpty)
        XCTAssertEqual(FeedSources.sources(country: "US", customURL: "https://example.org/feed.xml").count, 1)
        XCTAssertTrue(FeedSources.sources(country: "US", customURL: "http://insecure.example.org/feed").isEmpty)
    }

    @MainActor
    func testOfflineKeepsCachedItems() async throws {
        let container = Persistence.makeInMemory()
        let context = ModelContext(container)
        context.insert(KnowledgeItem(link: "https://example.org/old", title: "Cached", summary: "", sourceName: "RBI",
                                     publishedDate: nil, fetchedDate: Date().addingTimeInterval(-5 * 86_400)))
        try context.save()
        let result = await KnowledgeService(fetcher: FailingFetcher()).refresh(context: context, country: "IN", customURL: "")
        XCTAssertEqual(result, .offline)
        XCTAssertEqual(try context.fetch(FetchDescriptor<KnowledgeItem>()).count, 1)
    }

    @MainActor
    func testRefreshCachesItems() async throws {
        let container = Persistence.makeInMemory()
        let context = ModelContext(container)
        let xml = "<rss><channel><item><title>T</title><link>https://example.org/x</link><description>D</description></item></channel></rss>"
        let result = await KnowledgeService(fetcher: StaticFetcher(data: Data(xml.utf8))).refresh(context: context, country: "IN", customURL: "")
        XCTAssertEqual(result, .updated(2))
        XCTAssertEqual(try context.fetch(FetchDescriptor<KnowledgeItem>()).count, 1)
    }

    func testBuiltInEducationWorksOffline() {
        XCTAssertEqual(EducationLibrary.topics.count, 9)
    }
}
