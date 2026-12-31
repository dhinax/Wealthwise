import Foundation
import UIKit
import Vision

/// Turns OCR text lines into a draft entry. Always confirmed by the user before saving.
enum ReceiptParser {
    static func parse(lines: [String], now: Date = Date(), calendar: Calendar = .current) -> ParsedEntry {
        let joined = lines.joined(separator: "\n")
        return ParsedEntry(amount: amount(in: lines),
                           kind: .expense,
                           category: CategoryKeywords.match(joined, kind: .expense) ?? CategoryCatalog.miscellaneous,
                           title: merchant(in: lines) ?? "Receipt",
                           date: date(in: joined, now: now, calendar: calendar))
    }

    private static func amounts(in line: String) -> [Decimal] {
        guard let regex = try? NSRegularExpression(pattern: "(?<![\\d.])(\\d{1,3}(?:,\\d{2,3})*|\\d+)\\.(\\d{2})(?![\\d])") else { return [] }
        let ns = line as NSString
        return regex.matches(in: line, range: NSRange(location: 0, length: ns.length)).compactMap {
            Money.parse(ns.substring(with: $0.range))
        }
    }

    static func amount(in lines: [String]) -> Decimal? {
        var totals: [Decimal] = []
        var all: [Decimal] = []
        for line in lines {
            let lower = line.lowercased()
            let found = amounts(in: line)
            all += found
            let isTotalLine = lower.contains("total") && !lower.contains("subtotal") && !lower.contains("sub total") && !lower.contains("items")
                || lower.contains("amount due") || lower.contains("grand total") || lower.contains("net payable")
            if isTotalLine, let last = found.last { totals.append(last) }
        }
        return totals.max() ?? all.max()
    }

    static func merchant(in lines: [String]) -> String? {
        let skip = ["invoice", "receipt", "tax", "bill", "gstin", "cashier", "date", "time", "order"]
        for line in lines.prefix(6) {
            let t = line.trimmingCharacters(in: .whitespacesAndNewlines)
            let letters = t.filter { $0.isLetter }.count
            guard letters >= 3, letters * 2 >= t.count else { continue }
            if skip.contains(where: { t.lowercased().contains($0) }) { continue }
            return t.capitalized
        }
        return nil
    }

    static func date(in text: String, now: Date, calendar: Calendar) -> Date {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue) else { return now }
        let ns = text as NSString
        let limit = calendar.date(byAdding: .day, value: 1, to: now) ?? now
        for m in detector.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            if let d = m.date, d <= limit { return d }
        }
        return now
    }
}

enum ReceiptScanner {
    enum ScanError: Error { case unreadableImage, nothingRecognized }

    /// On-device text recognition with Apple's Vision framework. The image is never stored or uploaded.
    static func scan(_ image: UIImage) async throws -> ParsedEntry {
        guard let cg = image.cgImage else { throw ScanError.unreadableImage }
        let orientation = CGImagePropertyOrientation(image.imageOrientation)
        let lines: [String] = try await Task.detached(priority: .userInitiated) {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            let handler = VNImageRequestHandler(cgImage: cg, orientation: orientation, options: [:])
            try handler.perform([request])
            return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        }.value
        guard !lines.isEmpty else { throw ScanError.nothingRecognized }
        return ReceiptParser.parse(lines: lines)
    }
}

extension CGImagePropertyOrientation {
    init(_ o: UIImage.Orientation) {
        switch o {
        case .up: self = .up
        case .upMirrored: self = .upMirrored
        case .down: self = .down
        case .downMirrored: self = .downMirrored
        case .left: self = .left
        case .leftMirrored: self = .leftMirrored
        case .right: self = .right
        case .rightMirrored: self = .rightMirrored
        @unknown default: self = .up
        }
    }
}
