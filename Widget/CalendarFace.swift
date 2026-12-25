import AppIntents
import SwiftUI
import WidgetKit

struct CalendarFace: View {
    let page: CalendarPage
    let fullColor: Bool
    let dark: Bool
    // The preview harness drives the same native toggle style in either state.
    var previewStep: Int? = nil
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        GeometryReader { proxy in
            let layout = CalendarLayout(width: proxy.size.width, height: proxy.size.height, rows: page.rows,
                                        showsBalance: !page.isEmpty)
            ZStack(alignment: .topLeading) {
                MonthInk(page: page, layout: layout, fullColor: fullColor, dark: dark, interactive: true)
                    .id(page.month.serial)
                    .transition(.identity)
                arrow(-1, layout)
                arrow(1, layout)
                BindingRings(layout: layout, fullColor: fullColor, dark: dark)
                weekdays(layout).position(x: layout.width / 2, y: layout.weekdayCenter)
                ForEach([-1, 1], id: \.self) { step in
                    Image(systemName: step < 0 ? "chevron.left" : "chevron.right")
                        .font(.system(size: 13 * layout.scale, weight: .semibold))
                        .opacity(page.month.adding(step).isSelectable ? 1 : 0.25)
                        .position(x: layout.arrowX(step), y: layout.titleCenter)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .frame(width: layout.width, height: layout.height, alignment: .topLeading)
            .contentTransition(.identity)
            .animation(nil, value: page.month.serial)
            .transaction { transaction in
                transaction.animation = nil
                transaction.disablesAnimations = true
            }
        }
    }

    @ViewBuilder private func arrow(_ delta: Int, _ layout: CalendarLayout) -> some View {
        let x = layout.arrowX(delta)
        let label = Color.clear.frame(width: layout.controlSize, height: layout.controlSize)
            .contentShape(Rectangle())
        let move = BrowseCalendarIntent(page, by: delta)
        Group {
            if let neighbor = page.neighbor(by: delta) {
                let phase = page.month.serial.isMultiple(of: 2)
                Group {
                    if let previewStep {
                        Toggle(isOn: .constant(previewStep == delta ? !phase : phase)) { label }
                    } else {
                        Toggle(isOn: phase, intent: move) { label }
                    }
                }
                .toggleStyle(MonthTurnStyle(phase: phase, page: neighbor, layout: layout, arrowX: x,
                                             fullColor: fullColor, dark: dark))
            } else {
                Button(intent: move) { label }
                    .buttonStyle(.plain)
                    .disabled(!page.month.adding(delta).isSelectable)
            }
        }
        .frame(width: layout.controlSize, height: layout.controlSize)
        .transition(.identity)
        .contentTransition(.identity)
        .accessibilityLabel(delta < 0 ? "Previous month" : "Next month")
        .accessibilityAddTraits(.isButton)
        .position(x: x, y: layout.titleCenter)
    }

    private func weekdays(_ layout: CalendarLayout) -> some View {
        HStack(spacing: 0) {
            ForEach(page.weekdays, id: \.self) { name in
                Text(name)
                    .font(.system(size: 12 * layout.scale, weight: .medium))
                    .foregroundStyle(Color.primary.opacity(contrast == .increased ? 0.86 : 0.68))
                    .frame(width: layout.cellWidth)
            }
        }
        .accessibilityHidden(true)
    }
}

/// WidgetKit archives both toggle appearances. The selected appearance can
/// show a complete neighboring month before the intent returns. Only the
/// arrow is a control. The temporary page has no links or additional intents.
private struct MonthTurnStyle: ToggleStyle {
    let phase: Bool
    let page: CalendarPage
    let layout: CalendarLayout
    let arrowX: Double
    let fullColor: Bool
    let dark: Bool

    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: { configuration.label }
            .buttonStyle(.plain)
            .overlay {
                if configuration.isOn != phase {
                    let target = CalendarLayout(width: layout.width, height: layout.height, rows: page.rows,
                                                showsBalance: !page.isEmpty)
                    MonthInk(page: page, layout: target, fullColor: fullColor, dark: dark, interactive: false)
                        .background { TurningPaper(fullColor: fullColor, dark: dark) }
                        .offset(x: layout.width / 2 - arrowX, y: layout.height / 2 - layout.titleCenter)
                        .transition(.identity)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
    }
}

/// WidgetKit renders controls on separate surfaces. A solid paper behind
/// a turning page keeps old ink from showing through. The native desktop
/// material is left to the host once the updated timeline arrives.
private struct TurningPaper: View {
    let fullColor: Bool
    let dark: Bool

    var body: some View {
        if fullColor {
            Color(white: dark ? 0.115 : 0.997)
        } else if #available(macOS 15, *), let paper = dark ? Self.shadow : Self.light {
            // The desktop renders each image at reduced opacity when
            // inactive, even in full-colour mode. Reuse one tiny swatch.
            ZStack {
                ForEach(0..<5, id: \.self) { _ in
                    Image(decorative: paper, scale: 1)
                        .renderingMode(.original)
                        .resizable()
                        .widgetAccentedRenderingMode(.fullColor)
                }
            }
        } else {
            Color(white: dark ? 0.07 : 0.99)
        }
    }

    private static let shadow = pixel(0.07)
    private static let light = pixel(0.99)

    private static func pixel(_ white: CGFloat) -> CGImage? {
        guard let context = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.setFillColor(red: white, green: white, blue: white, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
        return context.makeImage()
    }
}

private struct MonthInk: View {
    let page: CalendarPage
    let layout: CalendarLayout
    let fullColor: Bool
    let dark: Bool
    let interactive: Bool
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        ZStack(alignment: .topLeading) {
            Group {
                if interactive {
                    Button(intent: BrowseCalendarIntent(page, by: 0)) { title }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(page.month.name) \(String(page.month.year)). Return to this month.")
                } else {
                    title
                }
            }
            .frame(width: layout.titleWidth, height: layout.controlSize, alignment: .leading)
            .position(x: layout.edge + layout.titleWidth / 2, y: layout.titleCenter)
            ForEach(page.cells.indices, id: \.self) { index in
                let center = layout.center(index)
                // Keep plain dates as text. Only today, service badges and
                // marked days need the more expensive control hierarchy.
                let cell = page.cells[index]
                if cell.today || cell.sticker != nil || (cell.active && cell.hasEvent) {
                    CalendarDay(cell: cell, layout: layout, fullColor: fullColor, dark: dark,
                                interactive: interactive)
                        .position(x: center.x, y: center.y)
                } else {
                    Text(String(cell.day.day))
                        .font(.system(size: layout.gridFont))
                        .monospacedDigit()
                        .lineLimit(1).fixedSize()
                        .frame(height: layout.highlight)
                        .opacity(cell.active ? 1 : (contrast == .increased ? 0.52 : 0.32))
                        .offset(y: -layout.scale)
                        .frame(width: layout.cellWidth, height: layout.cellHeight)
                        .position(x: center.x, y: center.y)
                        .accessibilityLabel(interactive && cell.active ? cell.day.longLabel : "")
                        .accessibilityHidden(!interactive || !cell.active)
                }
            }
            if !page.isEmpty {
                MonthlyBalance(page: page, layout: layout, interactive: interactive)
                    .position(x: layout.width / 2, y: layout.balanceCenter)
            }
        }
        .frame(width: layout.width, height: layout.height, alignment: .topLeading)
        .foregroundStyle(Color.primary)
    }

    private var title: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6 * layout.scale) {
            Text(page.month.name)
                .font(.system(size: 21 * layout.scale, weight: .semibold))
                .tracking(-0.45 * layout.scale)
            Text(String(page.month.year))
                .font(.system(size: 19 * layout.scale))
                .tracking(-0.3 * layout.scale)
                .foregroundStyle(Color.primary.opacity(contrast == .increased ? 0.86 : 0.68))
        }
        .lineLimit(1).minimumScaleFactor(0.8)
        .frame(height: layout.controlSize)
        .contentShape(Rectangle())
    }
}

struct BindingRings: View {
    let layout: CalendarLayout
    let fullColor: Bool
    let dark: Bool

    var body: some View {
        let u = layout.scale
        let top = layout.bindingTop
        let depth = layout.bindingHeight
        let metal = LinearGradient(colors: finish, startPoint: .leading, endPoint: .trailing)
        ZStack(alignment: .topLeading) {
            ForEach(0..<CalendarLayout.ringCount, id: \.self) { index in
                let x = layout.ring(index)
                Circle()
                    .fill(Color.primary.opacity(dark ? 0.2 : 0.26))
                    .frame(width: layout.socket, height: layout.socket)
                    .position(x: x, y: top + depth - 2 * u)
                Capsule()
                    .fill(metal)
                    .frame(width: 4.6 * u, height: depth)
                    .shadow(color: .black.opacity(fullColor ? 0.2 : 0), radius: 0.7 * u,
                            x: 0.35 * u, y: 0.6 * u)
                    .position(x: x, y: top + depth / 2)
            }
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    private var finish: [Color] {
        if fullColor {
            return (dark ? [0.38, 0.66, 0.88, 0.6, 0.37] : [0.48, 0.72, 0.97, 0.75, 0.48])
                .map { Color(white: $0) }
        }
        return [0.36, 0.66, 0.86, 0.62, 0.35].map { Color.primary.opacity($0) }
    }
}
