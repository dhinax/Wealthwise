import Foundation

struct AdvisorReply: Identifiable {
    let id = UUID()
    let text: String
    let insights: [Insight]
}

struct GlossaryEntry: Identifiable {
    let term: String
    let keywords: [String]
    let body: String
    var id: String { term }
}

/// Built-in educational text. Contains no live rates, prices or regulatory claims.
enum FinancialGlossary {
    static let entries: [GlossaryEntry] = [
        GlossaryEntry(term: "Emergency fund", keywords: ["emergency fund", "emergency"],
                      body: "An emergency fund is money set aside for unexpected costs such as job loss or medical bills. Many planners suggest three to six months of essential expenses, kept somewhere safe and easy to access. It is savings, not an investment: the goal is availability, not growth."),
        GlossaryEntry(term: "Savings rate", keywords: ["savings rate", "saving rate"],
                      body: "Savings rate is the share of income you keep after spending: (income - spending) / income. A higher rate means more room for goals and for absorbing shocks."),
        GlossaryEntry(term: "Compound interest", keywords: ["compound", "compounding"],
                      body: "Compounding means growth is earned on earlier growth as well as on the original amount. Over long periods it can matter a lot, but returns on investments are uncertain and can be negative. The simulator in this app uses hypothetical rates you choose."),
        GlossaryEntry(term: "Inflation", keywords: ["inflation"],
                      body: "Inflation is the general rise in prices over time, which reduces what a fixed amount of money can buy. Savings that earn less than inflation lose purchasing power. Check official statistics for current figures; this app does not guess them."),
        GlossaryEntry(term: "Diversification", keywords: ["diversif"],
                      body: "Diversification means spreading money across different kinds of assets so that one poor result does not dominate. It reduces some risks but does not remove the risk of loss."),
        GlossaryEntry(term: "Budget", keywords: ["budget"],
                      body: "A budget is a plan for how much you intend to spend per category. A common starting framework splits take-home income into needs, wants and savings, but the right split depends on your situation. Budgets work best when based on your own history, which is how this app suggests limits."),
        GlossaryEntry(term: "Debt-to-income ratio", keywords: ["debt-to-income", "debt to income", "dti"],
                      body: "Debt-to-income is the share of income going to debt repayments. Lenders often look at it, and a high figure leaves less room for saving and makes income shocks harder to absorb."),
        GlossaryEntry(term: "Investing vs saving", keywords: ["investing vs", "saving vs", "difference between saving"],
                      body: "Saving keeps money safe and accessible for near-term needs. Investing accepts the risk of loss in exchange for the possibility of higher long-term growth. Returns are never guaranteed. Emergency savings and high-interest debt are usually dealt with before investing."),
        GlossaryEntry(term: "Retirement planning", keywords: ["retirement", "pension"],
                      body: "Retirement planning estimates how much you will need when you stop earning and how much to set aside now. Start with your expected yearly spending, your time horizon and realistic return assumptions, and revisit regularly. Rules for retirement accounts differ by country, so check official sources."),
        GlossaryEntry(term: "SIP (systematic investment)", keywords: ["sip", "systematic"],
                      body: "A systematic investment plan invests a fixed amount at regular intervals. It builds a habit and spreads purchase timing, but it does not guarantee profit or protect against loss.")
    ]

    static func lookup(_ question: String) -> GlossaryEntry? {
        let q = question.lowercased()
        return entries.first { e in e.keywords.contains { q.contains($0) } }
    }
}

struct AdvisorEngine {
    let insightEngine: InsightEngine

    private var engine: FinanceEngine { insightEngine.engine }
    private var month: Date { insightEngine.month }
    private var currency: String { insightEngine.currency }
    private func fmt(_ v: Decimal) -> String { Money.format(v, currency: currency, fractionDigits: 0) }

    func reply(to question: String) -> AdvisorReply {
        let q = question.lowercased()
        if q.contains("borrow") || (q.contains("loan") && q.contains("invest")) {
            return AdvisorReply(text: "I do not recommend borrowing money to invest. Investments can lose value while the loan still has to be repaid with interest. Build an emergency fund and clear high-interest debt first.", insights: [])
        }
        if q.contains("invest") || q.contains("mutual fund") || q.contains("stock") || q.contains("where should i put") {
            return investingReply()
        }
        if (q.hasPrefix("what is") || q.hasPrefix("explain") || q.contains("meaning") || q.contains("what's") || q.contains("difference")),
           let g = FinancialGlossary.lookup(q) {
            return AdvisorReply(text: "\(g.term): \(g.body)", insights: [])
        }
        if let g = FinancialGlossary.lookup(q), !q.contains("my ") {
            return AdvisorReply(text: "\(g.term): \(g.body)", insights: [])
        }
        let insights = insightEngine.all()
        if q.contains("save") || q.contains("saving") {
            let withSaving = insights.filter { ($0.annualSaving ?? 0) > 0 }.sorted { ($0.annualSaving ?? 0) > ($1.annualSaving ?? 0) }
            let text = snapshot() + (withSaving.isEmpty ? "\n\nI cannot yet identify a specific saving opportunity from your records." : "\n\nThese are the biggest saving opportunities I can support with your records:")
            return AdvisorReply(text: text, insights: Array(withSaving.prefix(3)))
        }
        if q.contains("spend") || q.contains("expense") || q.contains("money going") {
            let cats = engine.categoryTotals(for: month).prefix(5)
            guard !cats.isEmpty else { return AdvisorReply(text: "There are no expenses recorded for this month yet.", insights: []) }
            let spending = engine.summary(for: month).spending
            let lines = cats.map { c -> String in
                let share = spending > 0 ? " (\(Money.round(c.total / spending * 100, scale: 0))%)" : ""
                return "• \(c.category): \(fmt(c.total))\(share)"
            }
            return AdvisorReply(text: "Your top spending categories this month:\n" + lines.joined(separator: "\n"), insights: Array(insights.filter { $0.id.hasPrefix("increase") }.prefix(2)))
        }
        if q.contains("goal") {
            let goals = insightEngine.goals
            guard !goals.isEmpty else { return AdvisorReply(text: "You have not created any goals yet. Add one in the Goals tab.", insights: []) }
            let lines = goals.map { g in "• \(g.name): \(Int(g.progress * 100))% (\(fmt(g.current)) of \(fmt(g.target)))" }
            return AdvisorReply(text: "Your goals:\n" + lines.joined(separator: "\n"), insights: insights.filter { $0.id.hasPrefix("goal") })
        }
        if q.contains("risk") {
            let risky = insights.filter { $0.tone == .risk || $0.tone == .warning }
            return AdvisorReply(text: risky.isEmpty ? "I did not find any financial risks that your records support." : "These are the risks your records support:", insights: Array(risky.prefix(4)))
        }
        return AdvisorReply(text: snapshot(), insights: Array(insights.prefix(3)))
    }

    private func snapshot() -> String {
        let s = engine.summary(for: month)
        guard s.hasData else {
            return "I do not have any records for this month yet, so I cannot give personalised advice. Record some income and expenses first."
        }
        var lines = ["Based on your current financial records for this month:"]
        lines.append("Income: \(fmt(s.income))")
        lines.append("Spending: \(fmt(s.spending))")
        lines.append("Savings: \(fmt(s.savings))")
        if let r = s.savingsRate { lines.append("Savings rate: \(r)%") } else { lines.append("Savings rate: not available (no income recorded)") }
        return lines.joined(separator: "\n")
    }

    private func investingReply() -> AdvisorReply {
        var text = "I can share educational guidance, not personal investment advice. Investments can lose value and returns are never guaranteed. Before considering any, your records suggest checking:"
        let s = engine.summary(for: month)
        var checks: [String] = []
        if let g = insightEngine.goals.first(where: { $0.isEmergencyFund }), let typical = engine.typicalMonthlySpending(asOf: month) {
            let months = (g.current / typical).doubleValue
            checks.append(String(format: "• Emergency fund: covers %.1f months of typical spending. Many planners aim for 3 to 6 before investing.", months))
        } else {
            checks.append("• Emergency fund: no goal or spending history yet, so I cannot assess it.")
        }
        if s.income > 0 {
            let emi = engine.categoryTotal(CategoryCatalog.loanEMI, in: month)
            checks.append(emi > 0 ? "• Debt: you pay \(fmt(emi)) in EMIs (\(Money.round(emi / s.income * 100, scale: 0))% of income). Clear high-interest debt first." : "• Debt: no Loan EMI recorded this month.")
        }
        if let r = s.savingsRate { checks.append("• Savings rate: \(r)% this month. Investing should come from surplus, never borrowed money.") }
        text += "\n" + checks.joined(separator: "\n")
        text += "\n\nUse the Planning simulator to explore hypothetical outcomes with return rates you choose. I do not recommend specific securities or products."
        return AdvisorReply(text: text, insights: [])
    }
}
