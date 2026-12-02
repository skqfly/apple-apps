import SwiftUI

struct WebsiteSettingsScreen: View {
    @AppStorage("blogAuthor") private var author = "skqfly"
    var body: some View {
        Form {
            Section("网站与仓库") {
                LabeledContent("站点域名", value: "mmddskq.top")
                LabeledContent("内容仓库", value: "skqfly/skqfly.github.io")
                LabeledContent("默认分支", value: "main")
                Link("在浏览器打开网站", destination: URL(string: "https://mmddskq.top")!)
            }

            Section("部署与提交记录") {
                LabeledContent("博客文章", value: "GitHub · Markdown")
                LabeledContent("说说与照片", value: "GitHub · 栖页发布")
                Link("查看 GitHub Pages 部署流水线", destination: DashboardService.actionsURL)
                Link("查看仓库提交历史", destination: URL(string: "https://github.com/skqfly/skqfly.github.io/commits/main")!)
            }

            Section("博客署名") {
                TextField("默认作者", text: $author)
                Text("栖页从网站仓库读取文章。请在 GitHub 的 src/content/posts/ 目录维护 Markdown 正文。每次发布会在仓库生成一个原子提交，随后由 GitHub Pages 自动部署。")
                    .font(.footnote).foregroundStyle(.secondary)
            }

            Section("线上独立栏目") {
                Link("作品项目页面", destination: URL(string: "https://mmddskq.top/projects")!)
                Link("朋友与友链页面", destination: URL(string: "https://mmddskq.top/friends")!)
            }
        }
        .scrollContentBackground(.hidden)
        .appPageBackground()
        .appNavigationTitle("网站与部署信息")
    }
}

struct AppearanceSettingsScreen: View {
    @AppStorage("appearance") private var appearance = "dark"
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
                                .foregroundStyle(Color.adaptiveAccent(colorScheme))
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
        }
        .scrollContentBackground(.hidden)
        .appPageBackground()
        .appNavigationTitle("外观")
    }

    private func selectAppearance(_ value: String) {
        guard appearance != value else { return }
        Haptics.selection()
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.22)) {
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
                .background(canvas, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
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

struct AppInformationScreen: View {
    var body: some View {
        Form {
            Section {
                LabeledContent("名称", value: "栖页 Qiye")
                LabeledContent("版本", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
            }
            Section {
                Link("应用源码", destination: URL(string: "https://github.com/skqfly/apple-apps")!)
                Link("个人网站", destination: URL(string: "https://mmddskq.top")!)
            }
        }
        .scrollContentBackground(.hidden)
        .appPageBackground()
        .appNavigationTitle("关于栖页")
    }
}
