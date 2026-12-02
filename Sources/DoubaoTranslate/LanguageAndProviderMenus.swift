import SwiftUI
import DoubaoTranslateCore

struct ProviderMenu: View {
    @ObservedObject var model: AppModel
    @State private var isExpanded = false

    var body: some View {
        Button {
            isExpanded.toggle()
        } label: {
            HStack(spacing: 6) {
                ProviderBadge(service: model.service, size: 17)
                Text(model.service.displayName)
                    .font(.system(size: 12, weight: .medium))
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(.secondary)
            }
            .padding(.leading, 5)
            .padding(.trailing, 8)
            .padding(.vertical, 4)
            .background(Color.primary.opacity(0.055))
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .popover(isPresented: $isExpanded, arrowEdge: .bottom) {
            VStack(spacing: 1) {
                ForEach(TranslationService.allCases, id: \.self) { service in
                    ProviderMenuRow(
                        service: service,
                        isSelected: service == model.service
                    ) {
                        model.selectService(service)
                        isExpanded = false
                    }
                }
            }
            .padding(4)
            .frame(width: 138)
        }
    }
}

private struct ProviderMenuRow: View {
    let service: TranslationService
    let isSelected: Bool
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                ProviderBadge(service: service, size: 16)
                Text(service.displayName)
                    .font(.system(size: 13))
                    .foregroundStyle(.primary)
                Spacer(minLength: 4)
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.primary)
                }
            }
            .padding(.horizontal, 7)
            .frame(height: 30)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isHovering ? Color.primary.opacity(0.05) : Color.clear)
            )
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
    }
}

struct LanguageSelectionBar: View {
    @ObservedObject var model: AppModel

    var body: some View {
        HStack(spacing: 8) {
            Menu {
                Button("自动检测") {
                    model.selectSourceLanguage(nil)
                }
                Divider()
                ForEach(model.languages) { language in
                    Button {
                        model.selectSourceLanguage(language.code)
                    } label: {
                        Text(language.detailLabel)
                    }
                }
            } label: {
                LanguageSelectorLabel(
                    title: model.sourceDisplayName,
                    subtitle: model.sourceLanguageCode == nil ? "AUTO" : nil
                )
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .buttonStyle(.plain)
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: 34)
            .background(Color(nsColor: .textBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(UITheme.border)
            }
            .frame(maxWidth: .infinity)

            Image(systemName: "arrow.right")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)

            Menu {
                ForEach(model.languages) { language in
                    Button {
                        model.selectTargetLanguage(language.code)
                    } label: {
                        Text(language.detailLabel)
                    }
                }
            } label: {
                LanguageSelectorLabel(title: model.targetDisplayName, subtitle: nil)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .buttonStyle(.plain)
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: 34)
            .background(Color(nsColor: .textBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(UITheme.border)
            }
            .frame(maxWidth: .infinity)
        }
    }
}

private struct LanguageSelectorLabel: View {
    let title: String
    let subtitle: String?

    var body: some View {
        HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 7, weight: .semibold))
                        .foregroundStyle(.tertiary)
                        .tracking(0.8)
                }
            }
            Spacer(minLength: 4)
            Image(systemName: "chevron.down")
                .font(.system(size: 8, weight: .bold))
                .foregroundStyle(.secondary)
        }
        .contentShape(Rectangle())
    }
}
