import Foundation

/// Turns receipt text such as "Rp1.250.000,00", "IDR 1,250,000.00" or "-Rp2.500,00" into Money.
struct MoneyReading {
    let locale: ResolvedLocale

    func money(in text: String, currency: String? = nil) -> Money? {
        let digitsStart = text.firstIndex(where: \.isNumber) ?? text.endIndex
        let isNegative = text[..<digitsStart].contains("-")
        let number = String(text[digitsStart...].filter { $0.isNumber || String($0) == locale.decimal })
        let normalized = number.replacingOccurrences(of: locale.decimal, with: ".")
        guard !number.isEmpty, let amount = Decimal(string: normalized, locale: Locale(identifier: "en_US_POSIX")) else { return nil }
        let written = Self.currencyCode(in: text)
        return Money(amount: isNegative ? -amount : amount, currency: currency ?? written ?? locale.currency)
    }

    /// A three-letter code written in the amount ("IDR 1,000.00", "USD 10,00"); "Rp" means rupiah.
    private static func currencyCode(in text: String) -> String? {
        if text.contains("Rp") { return "IDR" }
        let code = text.split(whereSeparator: { !$0.isLetter }).first { $0.count == 3 && $0.allSatisfy(\.isUppercase) }
        return code.map { String($0) }
    }
}

/// Parses receipt dates with the template's formats, in its language and time zone. A trailing
/// zone name such as "WIB" is dropped first: the template's time zone already says the same.
struct DateReading {
    let locale: ResolvedLocale

    func date(in text: String) -> Date? {
        let cleaned = Self.withoutZoneName(text.replacingOccurrences(of: " ,", with: ","))
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: locale.language)
        formatter.timeZone = locale.timeZone
        formatter.isLenient = false
        for format in locale.dateFormats {
            formatter.dateFormat = format
            if let date = formatter.date(from: cleaned) { return date }
        }
        return nil
    }

    private static func withoutZoneName(_ text: String) -> String {
        let words = text.split(separator: " ")
        guard let last = words.last, ["WIB", "WITA", "WIT"].contains(String(last)) else { return text }
        return words.dropLast().joined(separator: " ")
    }
}

enum AccountReading {
    /// The last four digits of a masked or full account or card number.
    static func lastFour(of text: String) -> String? {
        let digits = text.filter(\.isNumber)
        return digits.count >= 4 ? String(digits.suffix(4)) : nil
    }
}
