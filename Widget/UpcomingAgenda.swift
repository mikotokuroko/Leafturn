import SwiftUI
import WidgetKit

/// Calendar events only. This view deliberately has no subscription model.
struct UpcomingAgenda: View {
    let events: AgendaPresentation
    let instant: Date
    let fullColor: Bool
    @Environment(\.colorSchemeContrast) private var contrast

    private var secondaryInk: Color {
        Color.primary.opacity(contrast == .increased ? 0.88 : 0.7)
    }

    var body: some View {
        GeometryReader { proxy in
            let layout = AgendaLayout(width: proxy.size.width, height: proxy.size.height)
            let rows = events.rows(at: instant, limit: layout.capacity(cached: events.status == .cached))
            if layout.spacious {
                VStack(alignment: .leading, spacing: 0) {
                    header(layout)
                    if rows.isEmpty {
                        empty(layout)
                    } else {
                        VStack(spacing: 0) {
                            ForEach(rows) { row in event(row, layout) }
                        }
                        .padding(.top, layout.headerGap)
                    }
                }
                .padding(.horizontal, layout.side)
                .padding(.top, layout.top)
                .frame(width: layout.width, height: layout.height, alignment: .topLeading)
            } else {
                EventList(events: events, rows: rows, layout: layout, fullColor: fullColor)
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(Color.primary)
    }

    private func header(_ layout: AgendaLayout) -> some View {
        let u = layout.scale
        let today = CivilDate(local: instant)
        let label = "\(CivilDate.calendar.shortWeekdaySymbols[today.weekday - 1]) \(today.compact)"
        return Link(destination: events.destination) {
            HStack(alignment: .center, spacing: 5 * u) {
                Text("Upcoming")
                    .font(.system(size: (layout.spacious ? 19 : 17) * u, weight: .semibold))
                    .tracking(-0.35 * u)
                Spacer(minLength: 4 * u)
                Group {
                    if events.status == .cached, let date = events.checkedAt {
                        Text("Saved \(date.formatted(date: .omitted, time: .shortened))")
                    } else {
                        Text(label)
                    }
                }
                .font(.system(size: 12.5 * u, weight: .medium))
                .foregroundStyle(secondaryInk)
                Image(systemName: "chevron.right")
                    .font(.system(size: 10.5 * u, weight: .semibold))
                    .foregroundStyle(secondaryInk)
            }
            .lineLimit(1).minimumScaleFactor(0.8)
            .frame(width: layout.contentWidth, height: layout.headerHeight)
            .contentShape(Rectangle())
        }
        .accessibilityHint("Open Leafturn")
    }

    private func event(_ row: AgendaLine, _ layout: AgendaLayout) -> some View {
        let u = layout.scale
        return Link(destination: Leafturn.dayURL(row.date)) {
            HStack(spacing: 0) {
                Text(row.dayLabel)
                    .font(.system(size: (layout.spacious ? 13 : 12) * u, weight: .medium))
                    .foregroundStyle(secondaryInk)
                    .minimumScaleFactor(0.85)
                    .frame(width: layout.dayWidth - 7 * u, alignment: .leading)
                    .padding(.trailing, 7 * u)
                Capsule()
                    .fill(fullColor ? Color(rgb: row.color) : Color.primary.opacity(0.72))
                    .frame(width: 3 * u, height: (layout.spacious ? 31 : 21) * u)
                    .widgetAccentable()
                    .accessibilityHidden(true)
                Text(row.title)
                    .font(.system(size: (layout.spacious ? 14.5 : 13.5) * u, weight: .medium))
                    .lineLimit(layout.spacious ? 2 : 1)
                    .truncationMode(.tail)
                    .padding(.leading, 8 * u)
                Spacer(minLength: 7 * u)
                Text(row.timeLabel)
                    .font(.system(size: (layout.spacious ? 13 : 12) * u))
                    .monospacedDigit()
                    .minimumScaleFactor(0.85)
                    .foregroundStyle(secondaryInk)
                    .layoutPriority(1)
            }
            .lineLimit(1)
            .frame(width: layout.contentWidth, height: layout.rowHeight)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("\(row.dayLabel), \(row.title), \(row.timeLabel)")
        .accessibilityHint("View this day")
        .privacySensitive()
    }

    private func empty(_ layout: AgendaLayout) -> some View {
        Link(destination: events.destination) {
            HStack(spacing: 8 * layout.scale) {
                Image(systemName: "calendar")
                Text(events.emptyMessage)
            }
            .font(.system(size: 13.5 * layout.scale, weight: .medium))
            .foregroundStyle(secondaryInk)
            .frame(width: layout.contentWidth,
                   height: layout.height - layout.top * 2 - layout.headerHeight)
            .contentShape(Rectangle())
        }
    }
}

/// Full-width appointments. The left edge follows the calendar colour,
/// the title gets all the free space, and the time stays aligned on the right.
private struct EventList: View {
    let events: AgendaPresentation
    let rows: [AgendaLine]
    let layout: AgendaLayout
    let fullColor: Bool
    @Environment(\.colorSchemeContrast) private var contrast

    private var u: Double { layout.scale }
    private var muted: Color { Color.primary.opacity(contrast == .increased ? 0.86 : 0.67) }
    private var compact: Bool { rows.count == 4 }
    private var saved: Bool { events.status == .cached && events.checkedAt != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if saved, let checked = events.checkedAt {
                Link(destination: events.destination) {
                    Text("Saved \(checked.formatted(date: .omitted, time: .shortened))")
                        .font(.system(size: 11 * u, weight: .medium))
                        .foregroundStyle(muted)
                        .frame(width: layout.contentWidth, height: 18 * u, alignment: .leading)
                }
            }
            if rows.isEmpty {
                Link(destination: events.destination) {
                    Text(events.emptyMessage)
                        .font(.system(size: 14.5 * u, weight: .medium))
                        .multilineTextAlignment(.leading)
                        .foregroundStyle(muted)
                        .frame(width: layout.contentWidth, height: 58 * u, alignment: .leading)
                        .contentShape(Rectangle())
                }
            } else {
                ForEach(rows) { row in
                    Link(destination: Leafturn.dayURL(row.date)) {
                        HStack(spacing: 9 * u) {
                            Capsule()
                                .fill(fullColor ? Color(rgb: row.color) : Color.primary.opacity(0.74))
                                .frame(width: 3 * u, height: (compact ? 25 : 30) * u)
                                .widgetAccentable()
                            VStack(alignment: .leading, spacing: 0) {
                                Text(row.title)
                                    .font(.system(size: (compact ? 13 : 14.5) * u, weight: .semibold))
                                    .lineLimit(rows.count <= 2 ? 2 : 1)
                                    .truncationMode(.tail)
                                Text(row.dayLabel)
                                    .font(.system(size: (compact ? 11 : 12) * u, weight: .medium))
                                    .lineLimit(1)
                                    .foregroundStyle(muted)
                            }
                            Spacer(minLength: 0)
                            Text(row.timeLabel)
                                .font(.system(size: (compact ? 12.5 : 13.5) * u, weight: .medium))
                                .monospacedDigit().lineLimit(1)
                                .foregroundStyle(row.timeLabel == "Now" ? Color.primary : muted)
                                .layoutPriority(1)
                        }
                        .frame(width: layout.contentWidth,
                               height: layout.eventHeight(count: rows.count, cached: saved))
                        .contentShape(Rectangle())
                    }
                    .accessibilityLabel("\(row.dayLabel), \(row.title), \(row.timeLabel)")
                    .accessibilityHint("View this day")
                    .privacySensitive()
                }
            }
        }
        .frame(width: layout.width, height: layout.height)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Upcoming")
    }
}

/// For Macs with the fixed Extra Large Portrait family. The two smaller
/// families can also be placed independently, in either order.
struct PortraitCalendar: View {
    let page: CalendarPage
    let fullColor: Bool
    let dark: Bool

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let height = proxy.size.height
            let top = min(height * 0.60, max(width, height * 0.51))
            VStack(spacing: 0) {
                CalendarFace(page: page, fullColor: fullColor, dark: dark)
                    .frame(width: width, height: top)
                UpcomingAgenda(events: page.events, instant: page.instant, fullColor: fullColor)
                    .frame(width: width, height: height - top)
                    .overlay(alignment: .top) {
                        Rectangle().fill(Color.primary.opacity(0.16))
                            .frame(height: 0.65).padding(.horizontal, width * 0.06)
                    }
            }
        }
    }
}
