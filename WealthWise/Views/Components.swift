import SwiftUI

struct StatCard: View {
    let title: String
    let value: String
    var symbol: String? = nil
    var tint: Color = .accentColor
    var footnote: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                if let symbol { Image(systemName: symbol).foregroundStyle(tint) }
                Text(title).font(.subheadline).foregroundStyle(.secondary)
            }
            Text(value)
                .font(.title2.bold().monospacedDigit())
                .minimumScaleFactor(0.6)
                .lineLimit(1)
            if let footnote { Text(footnote).font(.caption).foregroundStyle(.secondary) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

struct CardContainer<Content: View>: View {
    let title: String?
    @ViewBuilder var content: Content

    init(_ title: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title { Text(title).font(.headline) }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

struct ProgressBar: View {
    let value: Double
    var tint: Color = .accentColor

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                Capsule().fill(tint).frame(width: max(0, min(1, value)) * geo.size.width)
            }
        }
        .frame(height: 8)
        .accessibilityValue("\(Int(max(0, min(1, value)) * 100)) percent")
    }
}

struct InsightCard: View {
    let insight: Insight
    let currency: String
    @State private var expanded = false

    private var color: Color {
        switch insight.tone {
        case .risk: return .red
        case .warning: return .orange
        case .positive: return .green
        case .info: return .blue
        }
    }

    private var symbol: String {
        switch insight.tone {
        case .risk: return "exclamationmark.octagon.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .positive: return "checkmark.seal.fill"
        case .info: return "lightbulb.fill"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: symbol).foregroundStyle(color).font(.title3)
                VStack(alignment: .leading, spacing: 4) {
                    Text(insight.title).font(.headline)
                    Text(insight.detected).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            if let saving = insight.annualSaving, saving > 0 {
                Label("Potential saving: \(Money.format(saving, currency: currency, fractionDigits: 0)) a year", systemImage: "arrow.down.circle")
                    .font(.subheadline.bold()).foregroundStyle(.green)
            }
            DisclosureGroup("Evidence, reasoning and assumptions", isExpanded: $expanded) {
                VStack(alignment: .leading, spacing: 8) {
                    if !insight.evidence.isEmpty {
                        section("Records used", insight.evidence.map { "• " + $0 }.joined(separator: "\n"))
                    }
                    section("Why it matters", insight.why)
                    section("What you can do", insight.action)
                    if !insight.assumptions.isEmpty {
                        section("Assumptions", insight.assumptions.map { "• " + $0 }.joined(separator: "\n"))
                    }
                }
                .padding(.top, 4)
            }
            .font(.footnote)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(alignment: .leading) { Rectangle().fill(color).frame(width: 4).clipShape(RoundedRectangle(cornerRadius: 2)) }
    }

    private func section(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption.bold()).foregroundStyle(.secondary)
            Text(text).font(.footnote)
        }
    }
}

struct DisclaimerFooter: View {
    var body: some View {
        Text("Educational guidance only, not licensed financial advice. Projections are hypothetical and returns are never guaranteed.")
            .font(.caption2)
            .foregroundStyle(.secondary)
    }
}

extension Color {
    static func band(_ band: HealthBand?) -> Color {
        switch band {
        case .healthy: return .green
        case .needsAttention: return .orange
        case .actionRequired: return .red
        case nil: return .gray
        }
    }
}

extension Date {
    var monthTitle: String { formatted(.dateTime.month(.wide).year()) }
}
