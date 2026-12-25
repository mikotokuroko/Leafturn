import ImageIO
import SwiftUI
import WidgetKit

extension Color {
    init(rgb: UInt32) {
        self.init(.sRGB, red: Double(rgb >> 16) / 255,
                  green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255)
    }
}

/// Decode the official artwork once per process at twice the largest
/// displayed size. The widget can render all badges without any network access.
private enum ServiceArtwork {
    static let images: [Mark: CGImage] = {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: 112
        ]
        var result: [Mark: CGImage] = [:]
        for mark in Mark.services {
            guard let file = mark.artworkFile,
                  let url = Bundle.main.url(forResource: file, withExtension: nil, subdirectory: "ServiceArtwork"),
                  let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { continue }
            result[mark] = image
        }
        return result
    }()
}

struct ServiceIcon: View {
    let mark: Mark
    let size: CGFloat
    var fullColor = true

    var body: some View {
        Group {
            if let art = ServiceArtwork.images[mark] {
                let icon = Image(decorative: art, scale: 2)
                    .renderingMode(.original).resizable().interpolation(.high)
                Group {
                    if #available(macOS 15, *) {
                        icon.widgetAccentedRenderingMode(.fullColor)
                    } else {
                        icon
                    }
                }
                .aspectRatio(1, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: size * 0.225, style: .continuous))
            } else {
                categoryIcon
            }
        }
        .frame(width: size, height: size)
        .shadow(color: .black.opacity(fullColor ? 0.14 : 0), radius: size * 0.048, y: size * 0.046)
        .accessibilityHidden(true)
    }

    private var categoryIcon: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.245, style: .continuous)
        return ZStack {
            shape.fill(fullColor ? Color(rgb: mark.colors.background) : Color.primary.opacity(0.15))
            if fullColor {
                shape.fill(LinearGradient(colors: [.white.opacity(0.11), .clear, .black.opacity(0.06)],
                                          startPoint: .topLeading, endPoint: .bottomTrailing))
            }
            shape.strokeBorder(fullColor ? Color.black.opacity(0.1) : Color.primary.opacity(0.32), lineWidth: 0.6)
            Image(systemName: mark.symbol)
                .resizable().scaledToFit().fontWeight(.semibold)
                .frame(width: size * 0.58, height: size * 0.58)
                .foregroundStyle(fullColor ? Color(rgb: mark.colors.foreground) : Color.primary)
                .widgetAccentable(!fullColor)
        }
    }
}
