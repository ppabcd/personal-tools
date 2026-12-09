import SwiftUI

/// The chosen month with its totals; the arrows step through months, never past the current one.
struct MonthHeader: View {
    @Binding var month: DateInterval
    let summary: MonthSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Button { month = MonthSummary.month(-1, after: month) } label: { Image(systemName: "chevron.left") }
                    .buttonStyle(.borderless)
                    .help("Previous month")
                Text(month.start.formatted(.dateTime.month(.wide).year())).font(.callout.weight(.semibold))
                Button { month = MonthSummary.month(1, after: month) } label: { Image(systemName: "chevron.right") }
                    .buttonStyle(.borderless)
                    .disabled(month.end > .now)
                    .help("Next month")
            }
            totals
        }
    }

    private var totals: some View {
        HStack(spacing: 10) {
            total("Spent", summary.spent, color: .primary)
            total("In", summary.received, color: .green)
            if summary.unreadCount > 0 {
                Text("\(summary.unreadCount) not read").font(.caption).foregroundStyle(.orange)
                    .help("Receipts no template could read yet aren't counted.")
            }
        }
    }

    private func total(_ title: String, _ amounts: [String: Decimal], color: Color) -> some View {
        HStack(spacing: 3) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(Self.formatted(amounts)).font(.caption.monospacedDigit().weight(.medium)).foregroundStyle(color)
        }
    }

    /// Rupiah first, then any other currency on its own.
    static func formatted(_ amounts: [String: Decimal]) -> String {
        guard !amounts.isEmpty else { return MoneyText.formatted(Money(amount: 0, currency: "IDR")) }
        return amounts.sorted { ($0.key == "IDR" ? "" : $0.key) < ($1.key == "IDR" ? "" : $1.key) }
            .map { MoneyText.formatted(Money(amount: $0.value, currency: $0.key)) }
            .joined(separator: " + ")
    }
}
