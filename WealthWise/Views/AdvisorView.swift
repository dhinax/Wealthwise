import SwiftUI
import SwiftData

struct AdvisorView: View {
    @EnvironmentObject private var settings: AppSettings
    @Query(sort: \TransactionRecord.date) private var records: [TransactionRecord]
    @Query private var goals: [Goal]
    @Query private var budgets: [Budget]

    private struct Message: Identifiable {
        let id = UUID()
        let fromUser: Bool
        let text: String
        var insights: [Insight] = []
    }

    @State private var messages: [Message] = []
    @State private var input = ""

    private let suggestions = [
        "How can I improve my financial situation?",
        "How can I save more?",
        "Where is my money going?",
        "What are my financial risks?",
        "Should I start investing?",
        "What is an emergency fund?"
    ]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            welcome
                            ForEach(messages) { m in
                                bubble(m).id(m.id)
                            }
                            DisclaimerFooter().padding(.top, 8)
                        }
                        .padding()
                    }
                    .onChange(of: messages.count) { _, _ in
                        if let last = messages.last { withAnimation { proxy.scrollTo(last.id, anchor: .bottom) } }
                    }
                }
                Divider()
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach(suggestions, id: \.self) { s in
                            Button(s) { ask(s) }.buttonStyle(.bordered).font(.footnote)
                        }
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 6)
                }
                HStack {
                    TextField("Ask your advisor…", text: $input)
                        .textFieldStyle(.roundedBorder)
                        .submitLabel(.send)
                        .onSubmit { ask(input) }
                        .accessibilityIdentifier("advisorField")
                    Button { ask(input) } label: { Image(systemName: "paperplane.fill") }
                        .disabled(input.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                .padding()
            }
            .navigationTitle("🧠 My AI Financial Advisor")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    NavigationLink { KnowledgeView() } label: { Image(systemName: "books.vertical") }
                        .accessibilityLabel("Financial knowledge")
                }
            }
        }
    }

    private var welcome: some View {
        CardContainer {
            Text("I analyse your own records on this iPhone. Nothing you record is sent anywhere. I explain what I found, which records support it, what to do and what I assumed.")
                .font(.subheadline)
        }
    }

    private func bubble(_ m: Message) -> some View {
        VStack(alignment: m.fromUser ? .trailing : .leading, spacing: 8) {
            Text(m.text)
                .padding(12)
                .background(m.fromUser ? Color.accentColor : Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .foregroundStyle(m.fromUser ? Color.white : Color.primary)
            ForEach(m.insights) { InsightCard(insight: $0, currency: settings.currencyCode) }
        }
        .frame(maxWidth: .infinity, alignment: m.fromUser ? .trailing : .leading)
    }

    private func ask(_ question: String) {
        let q = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        input = ""
        let engine = FinanceEngine(entries: records.map(\.entry))
        let ie = InsightEngine(engine: engine, goals: goals.map(\.info), budgets: budgets.map(\.info), currency: settings.currencyCode, month: Date())
        let reply = AdvisorEngine(insightEngine: ie).reply(to: q)
        messages.append(Message(fromUser: true, text: q))
        messages.append(Message(fromUser: false, text: reply.text, insights: reply.insights))
    }
}

struct KnowledgeView: View {
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.modelContext) private var context
    @Query(sort: \KnowledgeItem.fetchedDate, order: .reverse) private var items: [KnowledgeItem]

    @State private var status: String?
    @State private var refreshing = false
    private let service = KnowledgeService()

    private var sortedItems: [KnowledgeItem] {
        items.sorted { ($0.publishedDate ?? $0.fetchedDate) > ($1.publishedDate ?? $1.fetchedDate) }
    }

    var body: some View {
        List {
            Section {
                Text("Only general public information is requested from official feeds. No financial data of yours is ever included in these requests. Items show their source and dates; older cached items are labelled.")
                    .font(.footnote).foregroundStyle(.secondary)
                Button {
                    Task { await refresh() }
                } label: {
                    if refreshing { ProgressView() } else { Label("Refresh public updates", systemImage: "arrow.clockwise") }
                }
                .disabled(refreshing)
                if let status { Text(status).font(.footnote) }
            }

            Section("Latest from official sources (\(settings.countryCode))") {
                if items.isEmpty {
                    Text(FeedSources.sources(country: settings.countryCode, customURL: settings.customFeedURL).isEmpty
                         ? "No official feed is built in for this country. Add a feed address in Settings, or use the built-in lessons below."
                         : "Nothing cached yet. Connect to the internet and tap Refresh. Live information cannot be verified while offline.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                ForEach(sortedItems.prefix(40)) { item in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.title).font(.subheadline.bold())
                        if !item.summary.isEmpty { Text(item.summary).font(.footnote).foregroundStyle(.secondary).lineLimit(3) }
                        HStack(spacing: 6) {
                            Text(item.sourceName)
                            Text("·")
                            Text(item.publishedDate.map { "Published " + $0.formatted(date: .abbreviated, time: .omitted) } ?? "Publication date not provided")
                        }
                        .font(.caption2).foregroundStyle(.secondary)
                        HStack(spacing: 6) {
                            let current = Freshness.isCurrent(fetched: item.fetchedDate)
                            Text(current ? "Current" : "Older cached copy")
                                .font(.caption2.bold())
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background((current ? Color.green : Color.orange).opacity(0.2), in: Capsule())
                            Text("Fetched " + item.fetchedDate.formatted(date: .abbreviated, time: .shortened)).font(.caption2).foregroundStyle(.secondary)
                        }
                        if let url = URL(string: item.link) { Link("Open source", destination: url).font(.caption) }
                    }
                    .padding(.vertical, 2)
                }
            }

            Section("Built-in lessons (work offline, no live data)") {
                ForEach(EducationLibrary.topics) { t in
                    DisclosureGroup {
                        Text(t.body).font(.footnote)
                    } label: {
                        Label(t.title, systemImage: t.symbol)
                    }
                }
            }
            Section {
                Text("I do not provide live interest rates, market prices or regulatory facts unless they appear above with a source and date. If something cannot be verified, it is unavailable.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Financial Knowledge")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func refresh() async {
        refreshing = true
        defer { refreshing = false }
        let result = await service.refresh(context: context, country: settings.countryCode, customURL: settings.customFeedURL)
        switch result {
        case .updated(let n): status = "Updated with \(n) item(s)."
        case .offline: status = "Could not reach the sources. Showing cached items; they may be out of date."
        case .noSources: status = "No official feed is configured for this country."
        }
    }
}
