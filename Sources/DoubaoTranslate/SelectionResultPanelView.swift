import SwiftUI
import DoubaoTranslateCore

@MainActor
struct SelectionResultPanelView: View {
    @ObservedObject var model: AppModel = .shared
    var onClose: (() -> Void)?
    @AppStorage("pinSelectionPanelOnTop") private var pinOnTop = true
    @Environment(\.displayScale) private var displayScale
    /// 与系统窗口一致的圆角（实测主窗口约 11pt）。
    private let panelCornerRadius: CGFloat = 11
    /// 译文最多显示 5 行，超出后出现滚动条。
    private static let resultTextMaxVisibleHeight = TextLineMetrics.maxVisibleHeight(
        forLines: 5,
        fontSize: 15
    )

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("翻译")
                    .font(.system(size: 18, weight: .bold))
                    .overlay(
                        WindowDragArea()
                            .padding(.horizontal, -8)
                            .padding(.vertical, -2)
                    )
                // 标题与右侧按钮之间的空白区域也可拖动面板。
                WindowDragArea()
                    .frame(maxWidth: .infinity, minHeight: 24, maxHeight: 24)
                ProviderMenu(model: model)
                Button {
                    pinOnTop.toggle()
                } label: {
                    Image(systemName: pinOnTop ? "pin.fill" : "pin")
                        .font(.system(size: 10, weight: .bold))
                        .rotationEffect(.degrees(45))
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .foregroundStyle(
                    pinOnTop ? AnyShapeStyle(UITheme.accent) : AnyShapeStyle(.secondary)
                )
                .background(Color.primary.opacity(0.055))
                .clipShape(Circle())
                .help(
                    pinOnTop
                        ? "取消固定（点击外部将关闭面板）"
                        : "固定面板（只能手动关闭）"
                )
                Button {
                    onClose?()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .background(Color.primary.opacity(0.055))
                .clipShape(Circle())
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .padding(.bottom, 10)

            Divider()

            VStack(alignment: .leading, spacing: 12) {
                LanguageSelectionBar(model: model)

                VStack(alignment: .leading, spacing: 5) {
                    Text("原文")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Text(model.currentDisplayedSourceText)
                        .font(.system(size: 12))
                        .foregroundStyle(.primary.opacity(0.82))
                        .lineLimit(3)
                        .textSelection(.enabled)
                }

                Divider()
                    .opacity(0.65)

                TranslationResultContent(
                    model: model,
                    resultTextMaxVisibleHeight: Self.resultTextMaxVisibleHeight
                )
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .padding(14)
        }
        .frame(width: 420)
        .background(UITheme.windowBackground)
        .clipShape(RoundedRectangle(cornerRadius: panelCornerRadius, style: .continuous))
        .overlay {
            // 与主窗口一致的细边框：1 物理像素宽，窗口原点对齐像素网格后为清晰单像素。
            RoundedRectangle(cornerRadius: panelCornerRadius, style: .continuous)
                .strokeBorder(UITheme.windowBorder, lineWidth: 1 / displayScale)
        }
        .overlay(alignment: .top) {
            dragGrip
        }
    }

    /// 顶部整条横带都是拖拽区，中间显示拖拽手柄；按住可移动面板，悬停显示抓手光标。
    private var dragGrip: some View {
        ZStack {
            WindowDragArea()
            Image(systemName: "equal")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
                .allowsHitTesting(false)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 12)
        .padding(.top, 2)
    }
}
