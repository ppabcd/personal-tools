import SwiftUI

/// One recorded receipt: what was read from it, or that no template could read it yet.
struct TransactionRow: View {
    let entry: LedgerEntry

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: symbol)
                .foregroundStyle(tint)
                .frame(width: 16)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.callout).lineLimit(1)
                Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            if let transaction = entry.transaction {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(MoneyText.signed(transaction)).font(.callout.monospacedDigit()).foregroundStyle(tint)
                    if transaction.needsReview {
                        Text("Check").font(.caption2).foregroundStyle(.orange).help("Read from an incomplete email")
                    }
                }
            }
        }
        .padding(.vertical, 3)
    }

    private var title: String {
        guard let transaction = entry.transaction else { return entry.receipt.subject }
        return transaction.counterparty ?? transaction.channel ?? entry.receipt.subject
    }

    private var subtitle: String {
        guard let transaction = entry.transaction else { return "Not read yet · \(entry.receipt.from)" }
        let date = transaction.occurredAt.formatted(date: .abbreviated, time: .shortened)
        return [date, transaction.channel].compactMap { $0 }.joined(separator: " · ")
    }

    private var symbol: String {
        switch entry.transaction?.kind {
        case .income: "arrow.down.left"
        case .refund: "arrow.uturn.backward"
        case .transferOut: "arrow.up.right"
        case .expense: "cart"
        case nil: "questionmark.circle"
        }
    }

    private var tint: Color {
        switch entry.transaction?.kind {
        case .income, .refund: .green
        case .expense, .transferOut: .primary
        case nil: .secondary
        }
    }
}

enum MoneyText {
    static func formatted(_ money: Money) -> String {
        money.amount.formatted(.currency(code: money.currency).locale(Locale(identifier: "id_ID")))
    }

    /// Money in shows a plus, money out a minus.
    static func signed(_ transaction: Transaction) -> String {
        let isIncoming = transaction.kind == .income || transaction.kind == .refund
        return (isIncoming ? "+" : "−") + formatted(transaction.amount)
    }
}
