import SwiftUI
import DoubaoTranslateCore

enum UITheme {
    static let accent = Color(red: 0x4D / 255, green: 0x6B / 255, blue: 0xFE / 255)
    static let accentSoft = Color(red: 0.88, green: 0.93, blue: 1.0)
    static let border = Color.primary.opacity(0.09)
    static let muted = Color.secondary
    static let panelRadius: CGFloat = 8

    /// 主窗口背景：#EBEDEE（深色模式使用等效暗色）。
    static let windowBackground = Color(
        nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return isDark
                ? NSColor(srgbRed: 0.105, green: 0.108, blue: 0.114, alpha: 1)
                : NSColor(srgbRed: 0xEB / 255, green: 0xED / 255, blue: 0xEE / 255, alpha: 1)
        }
    )

    /// 与系统窗口边缘一致的细边框（1 物理像素宽）。
    /// 浅色下叠加后 ≈(200,201,202)，与主窗口边框实测 (205,205,205) 基本一致。
    static let windowBorder = Color(
        nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return isDark
                ? NSColor(white: 1, alpha: 0.18)
                : NSColor(white: 0, alpha: 0.15)
        }
    )
}

struct SurfaceBackground: ViewModifier {
    var radius: CGFloat = UITheme.panelRadius

    func body(content: Content) -> some View {
        content
            .background(Color(nsColor: .controlBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(UITheme.border)
            }
    }
}

extension View {
    func surface(radius: CGFloat = UITheme.panelRadius) -> some View {
        modifier(SurfaceBackground(radius: radius))
    }
}

struct ProviderBadge: View {
    let service: TranslationService
    var size: CGFloat = 28

    var body: some View {
        Image(nsImage: BrandIcon.image(for: service))
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .clipShape(clipShape)
            .frame(width: size, height: size)
    }

    private var clipShape: AnyShape {
        switch service {
        case .doubao:
            AnyShape(Circle())
        default:
            AnyShape(Rectangle())
        }
    }
}

/// 与豆包浏览器插件一致的引擎品牌图标：
/// 火山 logo 取自插件内联 SVG 的离线渲染，豆包头像取自插件 assets/icon.png，
/// 微软 logo 按插件内联 SVG 的官方坐标与色值绘制。
@MainActor
enum BrandIcon {
    static func image(for service: TranslationService) -> NSImage {
        if let cached = cache[service] {
            return cached
        }
        let image: NSImage
        switch service {
        case .huoshan:
            image = bundleImage(named: "huoshan_logo") ?? fallback(service)
        case .doubao:
            image = bundleImage(named: "doubao_avatar") ?? fallback(service)
        case .microsoft:
            image = microsoftLogo
        }
        cache[service] = image
        return image
    }

    private static var cache: [TranslationService: NSImage] = [:]

    private static func bundleImage(named name: String) -> NSImage? {
        guard let url = Bundle.module.url(forResource: name, withExtension: "png"),
              let image = NSImage(contentsOf: url)
        else {
            return nil
        }
        // 规范逻辑尺寸（点），避免图标被固有像素尺寸撑大。
        switch name {
        case "huoshan_logo":
            image.size = NSSize(width: 128, height: 128)
        case "doubao_avatar":
            image.size = NSSize(width: 40, height: 40)
        default:
            break
        }
        return image
    }

    private static func fallback(_ service: TranslationService) -> NSImage {
        NSImage(
            systemSymbolName: service.systemImage,
            accessibilityDescription: service.displayName
        ) ?? NSImage()
    }

    /// 微软四色方块：viewBox 24×24，方块边长 6.489，左上角起点 (4.871, 4.871) / (12.641, 12.64)。
    private static let microsoftLogo = NSImage(size: NSSize(width: 24, height: 24), flipped: false) { rect in
        let squares: [(x: CGFloat, y: CGFloat, color: NSColor)] = [
            (4.871, 12.640, NSColor(srgbRed: 0xF2 / 255, green: 0x50 / 255, blue: 0x22 / 255, alpha: 1)),
            (4.871, 4.871, NSColor(srgbRed: 0x00 / 255, green: 0xA4 / 255, blue: 0xEF / 255, alpha: 1)),
            (12.641, 12.640, NSColor(srgbRed: 0x7F / 255, green: 0xBA / 255, blue: 0x00 / 255, alpha: 1)),
            (12.641, 4.871, NSColor(srgbRed: 0xFF / 255, green: 0xB9 / 255, blue: 0x00 / 255, alpha: 1))
        ]
        let side: CGFloat = 6.489
        for square in squares {
            square.color.setFill()
            NSBezierPath(
                rect: NSRect(x: square.x, y: square.y, width: side, height: side)
            ).fill()
        }
        return true
    }
}

struct IconActionButton: View {
    let systemImage: String
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 12, weight: .medium))
                .frame(width: 26, height: 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .background(Color.primary.opacity(0.045))
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .help(help)
    }
}

private struct HeaderIconHoverModifier: ViewModifier {
    let size: CGFloat
    @State private var isHovering = false

    func body(content: Content) -> some View {
        content
            .frame(width: size, height: size)
            .contentShape(Rectangle())
            .background {
                Circle()
                    .fill(
                        isHovering
                            ? Color.primary.opacity(0.075)
                            : Color.clear
                    )
            }
            .onHover { hovering in
                isHovering = hovering
            }
            .animation(.easeOut(duration: 0.12), value: isHovering)
    }
}

extension View {
    func headerIconHover(size: CGFloat) -> some View {
        modifier(HeaderIconHoverModifier(size: size))
    }
}

struct ErrorBanner: View {
    let message: String
    var retry: (() -> Void)?

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.circle.fill")
                .foregroundStyle(Color(red: 0.78, green: 0.25, blue: 0.22))
            Text(message)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if let retry {
                Button("重试", action: retry)
                    .buttonStyle(.borderless)
                    .font(.system(size: 12, weight: .medium))
            }
        }
        .padding(10)
        .background(Color(red: 0.78, green: 0.25, blue: 0.22).opacity(0.07))
        .clipShape(RoundedRectangle(cornerRadius: UITheme.panelRadius, style: .continuous))
    }
}
