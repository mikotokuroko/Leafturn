import SwiftUI

/// One line below the calendar. Full amounts per service and payment
/// controls belong to the app's day view, never the events widget.
struct MonthlyBalance: View {
    let page: CalendarPage
    let layout: CalendarLayout
    var interactive = true
    @Environment(\.colorSchemeContrast) private var contrast

    private var unit: Double { layout.scale }
    @ViewBuilder var body: some View {
        if interactive {
            Link(destination: page.balance.available ? Leafturn.settingsURL : Leafturn.ratesURL) { line }
                .buttonStyle(.plain)
                .foregroundStyle(Color.primary)
                .accessibilityLabel("\(page.footerLabel), \(page.headline), \(page.currency.rawValue)")
                .accessibilityHint("Manage subscriptions and exchange rates")
        } else {
            line.accessibilityHidden(true)
        }
    }

    private var line: some View {
        HStack(alignment: .firstTextBaseline, spacing: 7 * unit) {
            Text(page.footerLabel)
                .font(.system(size: 13 * unit, weight: .medium))
                .foregroundStyle(Color.primary.opacity(contrast == .increased ? 0.86 : 0.68))
                .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            Text(page.headline)
                .font(.system(size: (page.balance.available ? 17.5 : 13.5) * unit,
                              weight: .semibold, design: .rounded))
                .tracking(-0.3 * unit).monospacedDigit()
                .minimumScaleFactor(0.62)
                .privacySensitive()
                .layoutPriority(1)
        }
        .lineLimit(1)
        .frame(width: layout.contentWidth, height: 46 * unit)
        .contentShape(Rectangle())
        .overlay(alignment: .top) {
            Rectangle().fill(Color.primary.opacity(contrast == .increased ? 0.36 : 0.16))
                .frame(height: 0.65 * unit)
        }
    }
}
