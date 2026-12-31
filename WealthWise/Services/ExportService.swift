import Foundation
import SwiftData
import UIKit

enum ExportService {
    /// CSV with text fields guarded against spreadsheet formula injection.
    static func csv(_ rows: [TxDTO]) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        var lines = ["Date,Type,Category,Description,Amount,PaymentMethod,Recurring,Notes"]
        for r in rows.sorted(by: { $0.date < $1.date }) {
            let cols = [f.string(from: r.date), r.kind, field(r.category), field(r.title), r.amount, field(r.paymentMethod), r.isRecurring ? "yes" : "no", field(r.notes)]
            lines.append(cols.joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    private static func field(_ text: String) -> String {
        var t = text.replacingOccurrences(of: "\r", with: " ").replacingOccurrences(of: "\n", with: " ")
        if let first = t.first, "=+-@".contains(first) { t = "'" + t }
        if t.contains(",") || t.contains("\"") { t = "\"" + t.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
        return t
    }

    /// Simple multi-page text PDF created with UIKit (no third-party code).
    static func pdf(title: String, sections: [ReviewSection]) -> Data {
        let page = CGRect(x: 0, y: 0, width: 612, height: 792)
        let margin: CGFloat = 50
        let width = page.width - margin * 2
        let titleAttrs: [NSAttributedString.Key: Any] = [.font: UIFont.boldSystemFont(ofSize: 22)]
        let headAttrs: [NSAttributedString.Key: Any] = [.font: UIFont.boldSystemFont(ofSize: 14)]
        let bodyAttrs: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 11)]
        let renderer = UIGraphicsPDFRenderer(bounds: page)
        return renderer.pdfData { ctx in
            var y: CGFloat = margin
            func newPage() { ctx.beginPage(); y = margin }
            func draw(_ text: String, _ attrs: [NSAttributedString.Key: Any], spacing: CGFloat) {
                let h = (text as NSString).boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude),
                                                        options: .usesLineFragmentOrigin, attributes: attrs, context: nil).height
                if y + h > page.height - margin { newPage() }
                (text as NSString).draw(in: CGRect(x: margin, y: y, width: width, height: h), withAttributes: attrs)
                y += h + spacing
            }
            newPage()
            draw(title, titleAttrs, spacing: 16)
            for s in sections {
                draw(s.heading, headAttrs, spacing: 6)
                for l in s.lines { draw(l, bodyAttrs, spacing: 3) }
                y += 10
            }
        }
    }

    /// Writes into the temporary directory with file protection, ready for ShareLink.
    static func writeTemp(_ data: Data, fileName: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        return url
    }
}

enum DataManager {
    /// Deletes every financial record, goal, budget, custom category and cached article.
    static func deleteAllRecords(context: ModelContext) throws {
        try context.delete(model: TransactionRecord.self)
        try context.delete(model: Goal.self)
        try context.delete(model: Budget.self)
        try context.delete(model: CustomCategory.self)
        try context.delete(model: KnowledgeItem.self)
        try context.save()
    }

    /// Full wipe: records, pending notifications and notification history, review history.
    static func deleteEverything(context: ModelContext, settings: AppSettings, notifications: NotificationService = .shared) throws {
        try deleteAllRecords(context: context)
        notifications.cancelAll()
        settings.reviewedMonths = []
    }
}
