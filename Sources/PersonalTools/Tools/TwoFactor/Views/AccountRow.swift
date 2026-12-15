import SwiftUI

struct AccountRow: View {
    private static let urgentSeconds = 5

    let account: OTPAccount
    let now: Date
    let isSelected: Bool
    let quickCopyNumber: Int?

    var body: some View {
        HStack(spacing: 10) {
            labels
            Spacer()
            if !account.backupCodes.isEmpty {
                BackupCodesBadge(unusedCount: account.backupCodes.unusedCount)
            }
            if let quickCopyNumber {
                Text("⌘\(quickCopyNumber)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.tertiary)
            }
            CountdownRing(secondsRemaining: secondsRemaining, period: account.period, isUrgent: isUrgent)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            isSelected ? Color.accentColor.opacity(0.15) : Color.clear,
            in: RoundedRectangle(cornerRadius: 8)
        )
        .contentShape(Rectangle())
    }

    private var labels: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(account.title)
                .fontWeight(.semibold)
                .lineLimit(1)
            if !account.subtitle.isEmpty {
                Text(account.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Text(readableCode)
                .font(.system(size: 20, weight: .medium, design: .monospaced))
                .foregroundStyle(isUrgent ? .red : .primary)
        }
    }

    private var secondsRemaining: Int { account.secondsRemaining(at: now) }
    private var isUrgent: Bool { secondsRemaining <= Self.urgentSeconds }

    private var readableCode: String {
        let code = account.code(at: now)
        let middle = code.index(code.startIndex, offsetBy: code.count / 2)
        return "\(code[..<middle]) \(code[middle...])"
    }
}

struct CountdownRing: View {
    let secondsRemaining: Int
    let period: Int
    let isUrgent: Bool

    var body: some View {
        ZStack {
            Circle().stroke(Color.secondary.opacity(0.2), lineWidth: 3)
            Circle()
                .trim(from: 0, to: CGFloat(secondsRemaining) / CGFloat(period))
                .stroke(isUrgent ? Color.red : Color.accentColor, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text("\(secondsRemaining)")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .frame(width: 26, height: 26)
    }
}

struct DeleteConfirmationRow: View {
    let title: String
    let onCancel: () -> Void
    let onConfirm: () -> Void

    var body: some View {
        HStack {
            Text("Delete \(title)?").lineLimit(1)
            Spacer()
            Button("Cancel", action: onCancel)
            Button("Delete", role: .destructive, action: onConfirm)
                .tint(.red)
        }
        .padding(10)
        .background(Color.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
    }
}
