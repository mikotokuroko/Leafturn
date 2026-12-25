import SwiftUI
import WidgetKit

/// Keep the entire cell as the day link, including the unrotated date badge.
struct CalendarDay: View {
    let cell: CalendarPage.Cell
    let layout: CalendarLayout
    let fullColor: Bool
    let dark: Bool
    var interactive = true
    @Environment(\.colorSchemeContrast) private var contrast

    private var unit: Double { layout.scale }
    private var marked: Bool { cell.active && (cell.hasEvent || cell.sticker != nil) }
    private var label: String {
        var value = cell.today ? "Today, " + cell.day.longLabel : cell.day.longLabel
        if cell.hasEvent { value += ", calendar events" }
        if let item = cell.sticker {
            value += item.count == 1 ? ", " + item.name : ", \(item.count) renewals"
            if item.allPaid { value += ", paid" }
        }
        return value
    }

    @ViewBuilder var body: some View {
        if !interactive {
            date.accessibilityHidden(true)
        } else if marked {
            Link(destination: Leafturn.dayURL(cell.day)) { date }
                .buttonStyle(.plain)
                .accessibilityLabel(label)
                .accessibilityHint("View this day")
        } else {
            date.accessibilityLabel(label).accessibilityHidden(!cell.active)
        }
    }

    private var date: some View {
        ZStack {
            if let item = cell.sticker {
                renewal(item)
            } else {
                numeral
            }
        }
        .frame(width: layout.cellWidth, height: layout.cellHeight)
        .overlay {
            if cell.hasEvent && cell.active {
                Circle()
                    .fill(fullColor ? Color(rgb: dark ? 0x7DBEFF : 0x1471D6) : Color.primary)
                    .frame(width: 3.5 * unit, height: 3.5 * unit)
                    .offset(x: cell.sticker == nil ? 0 : -3 * unit,
                            y: cell.sticker == nil
                                ? min(layout.cellHeight / 2 - 2.5 * unit, layout.highlight / 2 + 1.5 * unit)
                                : layout.markerY)
                    .accessibilityHidden(true)
            }
        }
        .contentShape(Rectangle())
    }

    private var numeral: some View {
        Text(String(cell.day.day))
            .font(.system(size: layout.gridFont, weight: cell.today ? .bold : .regular))
            .monospacedDigit()
            .lineLimit(1).fixedSize()
            .foregroundStyle(cell.today && fullColor ? Color.white : Color.primary)
            .frame(width: cell.today ? layout.highlight : nil, height: layout.highlight)
            .background {
                if cell.today {
                    Circle()
                        .fill(fullColor ? Color(rgb: 0xD83230) : Color.primary.opacity(0.14))
                        .overlay {
                            if !fullColor { Circle().strokeBorder(Color.primary, lineWidth: 1.3 * unit) }
                        }
                        .widgetAccentable()
                }
            }
            .opacity(cell.active ? 1 : (contrast == .increased ? 0.52 : 0.32))
            .offset(y: -1 * unit)
    }

    @ViewBuilder private func renewal(_ item: CalendarPage.Sticker) -> some View {
        let icon = ServiceIcon(mark: item.mark, size: layout.stickerSize, fullColor: fullColor)
            .rotationEffect(.degrees(item.tilt))
            .shadow(color: .black.opacity(fullColor ? 0.13 : 0), radius: 2.3 * unit, y: 1.2 * unit)
            .opacity(item.allPaid ? 0.78 : 1)
            .offset(x: -layout.stickerInset, y: -layout.stickerInset)
            .privacySensitive()

        if fullColor {
            icon
        } else {
            // WidgetKit can turn both the paper and the text into the same
            // tint. Leave a real opening in the icon so neither its artwork
            // nor an opaque fill can wash out the number.
            icon.frame(width: layout.cellWidth, height: layout.cellHeight)
                .clipShape(DateOpening(layout: layout), style: FillStyle(eoFill: true))
        }

        let size = layout.badgeSize
        let badge = RoundedRectangle(cornerRadius: size * 0.40, style: .continuous)
        let paper = fullColor ? Color(white: dark ? 0.23 : 0.99) : Color.primary.opacity(0.12)
        Text(String(cell.day.day))
            .font(.system(size: size * 0.665, weight: cell.today ? .bold : .semibold))
            .monospacedDigit().lineLimit(1).minimumScaleFactor(0.87)
            .foregroundStyle(cell.today && fullColor ? Color.white : Color.primary)
            .frame(width: size, height: size)
            .background {
                badge.fill(cell.today && fullColor ? Color(rgb: 0xD83230) : paper)
                    .shadow(color: .black.opacity(dark ? 0.38 : 0.19), radius: 1.3 * unit, y: 0.6 * unit)
            }
            .overlay {
                if !fullColor {
                    badge.strokeBorder(Color.primary.opacity(cell.today ? 1 : 0.35),
                                       lineWidth: (cell.today ? 1.25 : 0.6) * unit)
                } else {
                    badge.strokeBorder(Color.primary.opacity(dark ? 0.18 : 0.08), lineWidth: 0.5 * unit)
                }
            }
            .offset(x: layout.badgeX, y: layout.badgeY)
    }
}

private struct DateOpening: Shape {
    let layout: CalendarLayout

    func path(in rect: CGRect) -> Path {
        let size = layout.badgeSize
        let opening = CGRect(x: rect.midX + layout.badgeX - size / 2,
                             y: rect.midY + layout.badgeY - size / 2, width: size, height: size)
        var path = Path(rect)
        path.addRoundedRect(in: opening, cornerSize: CGSize(width: size * 0.4, height: size * 0.4),
                            style: .continuous)
        return path
    }
}
