import SwiftUI

// MARK: - Dynamic App Version Metadata

enum AppVersionInfo {
    static var shortVersion: String {
        let raw = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? "—" : trimmed
    }

    static var buildNumber: String {
        let raw = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? "—" : trimmed
    }

    static var displayTag: String {
        shortVersion == "—" ? "—" : "v\(shortVersion)"
    }

    static var fullDisplay: String {
        if shortVersion == "—" && buildNumber == "—" {
            return "—"
        }
        if buildNumber == "—" {
            return "版本 \(shortVersion)"
        }
        return "版本 \(shortVersion) (Build \(buildNumber))"
    }
}

// MARK: - Unified Settings & Grouped-Form Building Blocks

/// Circular colorful SF Symbol badge inspired by iOS 26 Settings rows.
struct SettingsCircleIcon: View {
    let systemImage: String
    let color: Color
    var size: CGFloat = 30

    var body: some View {
        ZStack {
            Circle()
                .fill(color)
                .overlay {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [Color.white.opacity(0.18), Color.clear],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                }

            Image(systemName: systemImage)
                .font(.system(size: size * 0.45, weight: .semibold))
                .symbolRenderingMode(.monochrome)
                .foregroundStyle(.white)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct MonochromeFormIcon: View {
    let systemImage: String
    var isProminent: Bool = false
    var isDestructive: Bool = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let accent = Color.adaptiveAccent(colorScheme)
        let onAccent = Color.adaptiveOnAccent(colorScheme)
        let foreground: Color = isDestructive
            ? (colorScheme == .dark ? .actionDestructiveOnDark : .actionDestructive)
            : isProminent ? onAccent : accent
        let background: Color = isDestructive
            ? Color.red.opacity(colorScheme == .dark ? 0.16 : 0.09)
            : isProminent ? accent : Color.primary.opacity(colorScheme == .dark ? 0.09 : 0.055)

        Image(systemName: systemImage)
            .font(.system(size: 13.5, weight: .semibold))
            .symbolRenderingMode(.monochrome)
            .foregroundStyle(foreground)
            .frame(width: 28, height: 28)
            .background(background, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .accessibilityHidden(true)
    }
}

struct MonochromeStatusPill: View {
    enum Tone {
        case subtle
        case accented
        case prominent
        case destructive
        case solidProminent
        case solidDestructive
    }

    let text: String
    var tone: Tone = .subtle
    @Environment(\.colorScheme) private var colorScheme

    private var isSolidBadge: Bool {
        tone == .solidProminent || tone == .solidDestructive
    }

    var body: some View {
        let accent = Color.adaptiveAccent(colorScheme)
        let onAccent = Color.adaptiveOnAccent(colorScheme)

        Text(text)
            .font(isSolidBadge ? .footnote.weight(.semibold).monospacedDigit() : .caption.weight(.semibold).monospacedDigit())
            .lineLimit(1)
            .foregroundStyle(foreground(accent: accent, onAccent: onAccent))
            .frame(minWidth: isSolidBadge ? 14 : 0)
            .padding(.horizontal, isSolidBadge ? 8 : 9)
            .padding(.vertical, isSolidBadge ? 3 : 3.5)
            .background(background(accent: accent), in: Capsule())
    }

    private func foreground(accent: Color, onAccent: Color) -> Color {
        switch tone {
        case .subtle:
            return .secondary
        case .accented:
            return accent
        case .prominent:
            return onAccent
        case .destructive:
            return colorScheme == .dark ? .actionDestructiveOnDark : .actionDestructive
        case .solidProminent, .solidDestructive:
            return .white
        }
    }

    private func background(accent: Color) -> Color {
        switch tone {
        case .subtle:
            return Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.06)
        case .accented:
            return Color.primary.opacity(colorScheme == .dark ? 0.14 : 0.085)
        case .prominent:
            return accent
        case .destructive:
            return Color.red.opacity(colorScheme == .dark ? 0.18 : 0.10)
        case .solidProminent:
            return .blue
        case .solidDestructive:
            return .red
        }
    }
}

struct FormInfoRow: View {
    let title: String
    let systemImage: String
    let value: String
    var iconColor: Color? = nil
    var isMonospaced: Bool = false
    var isMonospacedDigit: Bool = false

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 6) {
                rowLabel
                valueText
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
        } else {
            LabeledContent {
                valueText
                    .multilineTextAlignment(.trailing)
                    .lineLimit(1)
                    .truncationMode(.middle)
            } label: {
                rowLabel
            }
        }
    }

    private var rowLabel: some View {
        HStack(spacing: 12) {
            Group {
                if let iconColor {
                    SettingsCircleIcon(systemImage: systemImage, color: iconColor)
                } else {
                    MonochromeFormIcon(systemImage: systemImage)
                }
            }
            .accessibilityHidden(true)

            Text(title)
                .foregroundStyle(.primary)
        }
    }

    private var valueText: some View {
        Text(value)
            .font(valueFont)
            .foregroundStyle(.secondary)
    }

    private var valueFont: Font {
        if isMonospaced {
            return .subheadline.monospaced()
        }
        if isMonospacedDigit {
            return .subheadline.monospacedDigit()
        }
        return .subheadline
    }
}

struct FormExternalLinkRow: View {
    let title: String
    var subtitle: String? = nil
    let systemImage: String
    var iconColor: Color? = nil
    let destination: URL

    var body: some View {
        Link(destination: destination) {
            HStack(spacing: 12) {
                if let iconColor {
                    SettingsCircleIcon(systemImage: systemImage, color: iconColor)
                } else {
                    MonochromeFormIcon(systemImage: systemImage)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.body)
                        .foregroundStyle(.primary)
                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                Image(systemName: "arrow.up.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
    }
}

// MARK: - Website Settings

struct WebsiteSettingsScreen: View {
    @AppStorage("blogAuthor") private var author = "skqfly"

    var body: some View {
        Form {
            Section {
                FormInfoRow(title: "站点域名", systemImage: "globe", value: "mmddskq.top", iconColor: .teal, isMonospaced: true)
                FormInfoRow(title: "内容仓库", systemImage: "shippingbox.fill", value: "skqfly/skqfly.github.io", iconColor: .blue, isMonospaced: true)
                FormInfoRow(title: "默认分支", systemImage: "arrow.triangle.branch", value: "main", iconColor: .indigo, isMonospaced: true)
                FormExternalLinkRow(
                    title: "在浏览器打开网站",
                    subtitle: "mmddskq.top",
                    systemImage: "safari.fill",
                    iconColor: .cyan,
                    destination: URL(string: "https://mmddskq.top")!
                )
            } header: {
                Text("网站与仓库")
            }

            Section {
                FormInfoRow(title: "博客文章", systemImage: "doc.text.fill", value: "GitHub · Markdown", iconColor: .blue)
                FormInfoRow(title: "说说与照片", systemImage: "photo.on.rectangle.angled", value: "GitHub · 栖页发布", iconColor: .green)
                FormExternalLinkRow(
                    title: "查看 GitHub Pages 部署流水线",
                    subtitle: "GitHub Actions",
                    systemImage: "list.bullet.rectangle",
                    iconColor: .orange,
                    destination: DashboardService.actionsURL
                )
                FormExternalLinkRow(
                    title: "查看仓库提交历史",
                    subtitle: "commits/main",
                    systemImage: "clock.arrow.circlepath",
                    iconColor: .purple,
                    destination: URL(string: "https://github.com/skqfly/skqfly.github.io/commits/main")!
                )
            } header: {
                Text("部署与提交记录")
            }

            Section {
                HStack(spacing: 12) {
                    SettingsCircleIcon(systemImage: "person.text.rectangle.fill", color: .indigo)
                    Text("默认作者")
                        .foregroundStyle(.primary)
                        .fixedSize()
                    Spacer(minLength: 12)
                    TextField("默认作者", text: $author)
                        .font(.subheadline)
                        .multilineTextAlignment(.trailing)
                        .foregroundStyle(.secondary)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
            } header: {
                Text("博客署名")
            } footer: {
                Text("栖页从网站仓库读取文章。请在 GitHub 的 src/content/posts/ 目录维护 Markdown 正文。每次发布会在仓库生成一个原子提交，随后由 GitHub Pages 自动部署。")
            }

            Section {
                FormExternalLinkRow(
                    title: "作品项目页面",
                    subtitle: "mmddskq.top/projects",
                    systemImage: "square.grid.2x2.fill",
                    iconColor: .blue,
                    destination: URL(string: "https://mmddskq.top/projects")!
                )
                FormExternalLinkRow(
                    title: "朋友与友链页面",
                    subtitle: "mmddskq.top/friends",
                    systemImage: "person.2.fill",
                    iconColor: .pink,
                    destination: URL(string: "https://mmddskq.top/friends")!
                )
            } header: {
                Text("线上独立栏目")
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .appPageBackground()
        .appNavigationTitle("网站与部署信息")
    }
}

// MARK: - Appearance Settings

@MainActor
struct AppearanceSettingsScreen: View {
    @AppStorage("appearance") private var appearance = "dark"
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var preferences: DesignPreferences { .shared }

    private var atmosphereBinding: Binding<Bool> {
        Binding(
            get: { preferences.atmosphereEnabled },
            set: { next in
                Haptics.selection()
                withAnimation(MotionTokens.shared.tabAnimation(reduceMotion: reduceMotion)) {
                    preferences.atmosphereEnabled = next
                }
            }
        )
    }

    private var reducedEffectsBinding: Binding<Bool> {
        Binding(
            get: { preferences.reduceVisualEffects },
            set: { next in
                Haptics.selection()
                withAnimation(MotionTokens.shared.tabAnimation(reduceMotion: reduceMotion)) {
                    preferences.reduceVisualEffects = next
                }
            }
        )
    }

    private var hapticsBinding: Binding<Bool> {
        Binding(
            get: { preferences.hapticsEnabled },
            set: { next in
                preferences.hapticsEnabled = next
                if next {
                    Haptics.selection()
                }
            }
        )
    }

    var body: some View {
        Form {
            Section {
                HStack(spacing: 16) {
                    appearancePreviewCard(
                        title: "浅色",
                        value: "light",
                        isDarkPreview: false
                    )
                    appearancePreviewCard(
                        title: "深色",
                        value: "dark",
                        isDarkPreview: true
                    )
                }
                .padding(.vertical, 10)

                Button {
                    selectAppearance("system")
                } label: {
                    HStack(spacing: 12) {
                        SettingsCircleIcon(
                            systemImage: "circle.lefthalf.filled",
                            color: .indigo
                        )
                        VStack(alignment: .leading, spacing: 2) {
                            Text("跟随系统")
                                .font(.body)
                                .foregroundStyle(.primary)
                            Text("自动随 iOS 浅色与深色外观切换")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 8)
                        if appearance == "system" {
                            Image(systemName: "checkmark")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Color.blue)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("跟随系统")
                .accessibilityAddTraits(appearance == "system" ? .isSelected : [])
            } header: {
                Text("外观模式")
            } footer: {
                Text("栖页采用极简黑白灰单色设计：浅色模式以墨黑为主强调色，深色模式自动切换为冷白，保持纯净克制的阅读与创作体验。")
            }

            Section {
                Toggle(isOn: atmosphereBinding) {
                    HStack(spacing: 12) {
                        SettingsCircleIcon(systemImage: "sparkles", color: .cyan)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("氛围背景")
                                .foregroundStyle(.primary)
                            Text(
                                preferences.isReducedVisualEffects(systemReduceTransparency: reduceTransparency)
                                    ? "减弱视觉效果已开启，当前使用纯色背景"
                                    : "在页面底层铺设冷暖光晕，增强层次感"
                            )
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                    }
                }
                .disabled(preferences.isReducedVisualEffects(systemReduceTransparency: reduceTransparency))
                .accessibilityIdentifier("appearance-atmosphere-toggle")

                Toggle(isOn: reducedEffectsBinding) {
                    HStack(spacing: 12) {
                        SettingsCircleIcon(systemImage: "square.on.square.dashed", color: .gray)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("减弱视觉效果")
                                .foregroundStyle(.primary)
                            Text("关闭玻璃透视与表面高光，使用高对比纯色表面")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .accessibilityIdentifier("appearance-reduce-effects-toggle")

                Toggle(isOn: hapticsBinding) {
                    HStack(spacing: 12) {
                        SettingsCircleIcon(systemImage: "waveform.path", color: .teal)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("触感反馈")
                                .foregroundStyle(.primary)
                            Text("轻触按钮、切换筛选与发布完成时提供细腻震动")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .accessibilityIdentifier("appearance-haptics-toggle")
            } header: {
                Text("视觉与交互")
            } footer: {
                Text("同时遵循系统「辅助功能 → 降低透明度」与「减弱动态效果」设置。")
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .appPageBackground()
        .appNavigationTitle("外观与交互")
    }

    @MainActor
    private func selectAppearance(_ value: String) {
        guard appearance != value else { return }
        Haptics.selection()
        withAnimation(MotionTokens.shared.tabAnimation(reduceMotion: reduceMotion)) {
            appearance = value
        }
    }

    private func appearancePreviewCard(title: String, value: String, isDarkPreview: Bool) -> some View {
        let isSelected = appearance == value
        let canvas = isDarkPreview
            ? Color(red: 0.0667, green: 0.0706, blue: 0.0941)
            : Color(red: 0.9882, green: 0.9882, blue: 0.9922)
        let card = isDarkPreview
            ? Color(red: 0.1059, green: 0.1137, blue: 0.1490)
            : Color.white
        let ink = isDarkPreview ? AppTheme.darkAccentColor : AppTheme.lightAccentColor
        let onInk = isDarkPreview ? AppTheme.lightAccentColor : Color.white
        let line = isDarkPreview ? Color.white.opacity(0.20) : Color.black.opacity(0.14)
        let subtleLine = isDarkPreview ? Color.white.opacity(0.11) : Color.black.opacity(0.08)
        let previewRamp: [Double] = [0.16, 0.38, 0.66, 0.94]

        return Button {
            selectAppearance(value)
        } label: {
            VStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 5) {
                        Capsule()
                            .fill(ink)
                            .frame(width: 30, height: 6)
                        Spacer()
                        Circle()
                            .fill(ink.opacity(0.16))
                            .frame(width: 12, height: 12)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Capsule()
                            .fill(ink.opacity(0.85))
                            .frame(width: 48, height: 5)
                        Capsule()
                            .fill(line)
                            .frame(maxWidth: .infinity)
                            .frame(height: 4)
                        Capsule()
                            .fill(subtleLine)
                            .frame(width: 64, height: 4)
                    }
                    .padding(9)
                    .background(card, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(
                                isDarkPreview ? Color.white.opacity(0.08) : Color.black.opacity(0.06),
                                lineWidth: 0.75
                            )
                    }

                    HStack(spacing: 4) {
                        ForEach(0..<4, id: \.self) { idx in
                            RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                                .fill(ink.opacity(previewRamp[idx]))
                                .frame(width: 9, height: 9)
                        }
                        Spacer()
                        Capsule()
                            .fill(ink)
                            .frame(width: 24, height: 11)
                            .overlay {
                                Capsule()
                                    .fill(onInk)
                                    .frame(width: 10, height: 2.5)
                            }
                    }
                }
                .padding(11)
                .frame(maxWidth: .infinity)
                .background {
                    let previewShape = RoundedRectangle(cornerRadius: 16, style: .continuous)
                    ZStack {
                        previewShape.fill(canvas)
                        if preferences.showsAtmosphere(systemReduceTransparency: reduceTransparency) {
                            previewShape.fill(
                                LinearGradient(
                                    colors: [
                                        (isDarkPreview
                                            ? Color(red: 0.34, green: 0.44, blue: 0.74).opacity(0.32)
                                            : Color(red: 0.78, green: 0.86, blue: 1.00).opacity(0.45)),
                                        .clear
                                    ],
                                    startPoint: .topTrailing,
                                    endPoint: .bottomLeading
                                )
                            )
                        }
                    }
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(
                            isSelected
                                ? Color.adaptiveAccent(colorScheme)
                                : Color.primary.opacity(colorScheme == .dark ? 0.14 : 0.10),
                            lineWidth: isSelected ? 2 : 1
                        )
                }

                Text(title)
                    .font(.subheadline.weight(isSelected ? .semibold : .regular))
                    .foregroundStyle(.primary)

                ZStack {
                    if isSelected {
                        Circle()
                            .fill(Color.adaptiveAccent(colorScheme))
                            .frame(width: 22, height: 22)
                        Image(systemName: "checkmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(Color.adaptiveOnAccent(colorScheme))
                    } else {
                        Circle()
                            .strokeBorder(Color.secondary.opacity(0.45), lineWidth: 1.5)
                            .frame(width: 22, height: 22)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - About Qiye

struct AppInformationScreen: View {
    var body: some View {
        Form {
            Section {
                VStack(spacing: 10) {
                    Image("AboutAppIcon")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 72, height: 72)
                        .clipShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
                    .accessibilityHidden(true)

                    VStack(spacing: 4) {
                        Text("栖页")
                            .font(.title2.weight(.bold))
                            .foregroundStyle(.primary)

                        Text("极简个人站点写作与内容管理")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    MonochromeStatusPill(text: AppVersionInfo.fullDisplay, tone: .subtle)
                        .padding(.top, 2)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 4, trailing: 16))
            }

            Section {
                FormInfoRow(title: "名称", systemImage: "app.badge.fill", value: "栖页 Qiye", iconColor: .blue)
                FormInfoRow(title: "版本", systemImage: "tag.fill", value: AppVersionInfo.shortVersion, iconColor: .indigo, isMonospacedDigit: true)
                FormInfoRow(title: "构建号", systemImage: "hammer.fill", value: AppVersionInfo.buildNumber, iconColor: .orange, isMonospacedDigit: true)
            } header: {
                Text("应用信息")
            }

            Section {
                FormExternalLinkRow(
                    title: "应用源码",
                    subtitle: "github.com/skqfly/apple-apps",
                    systemImage: "chevron.left.forwardslash.chevron.right",
                    iconColor: .purple,
                    destination: URL(string: "https://github.com/skqfly/apple-apps")!
                )
                FormExternalLinkRow(
                    title: "个人网站",
                    subtitle: "mmddskq.top",
                    systemImage: "globe",
                    iconColor: .teal,
                    destination: URL(string: "https://mmddskq.top")!
                )
            } header: {
                Text("相关链接")
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .appPageBackground()
        .appNavigationTitle("关于栖页")
    }
}
