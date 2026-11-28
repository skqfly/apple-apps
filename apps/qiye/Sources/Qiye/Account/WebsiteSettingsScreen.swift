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
    @State private var theme = AppTheme.shared
    @State private var customColor: Color = AppTheme.shared.accentColor
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Form {
            Section("显示模式") {
                Picker("外观模式", selection: $appearance) {
                    Text("跟随系统").tag("system")
                    Text("浅色").tag("light")
                    Text("深色").tag("dark")
                }
                .pickerStyle(.inline)
            }

            Section {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text("预设颜色")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        HStack(spacing: 5) {
                            Circle()
                                .fill(Color.adaptiveAccent(colorScheme))
                                .frame(width: 8, height: 8)
                            Text(theme.selectedHex.uppercased())
                                .font(.caption2.monospaced())
                                .foregroundStyle(.secondary)
                        }
                    }

                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 4), spacing: 14) {
                        ForEach(AppTheme.presets) { preset in
                            Button {
                                theme.selectPreset(preset)
                                customColor = preset.color
                            } label: {
                                VStack(spacing: 6) {
                                    ZStack {
                                        Circle()
                                            .fill(preset.color)
                                            .frame(width: 44, height: 44)
                                            .shadow(color: preset.color.opacity(0.32), radius: 4, y: 2)

                                        if theme.selectedHex.uppercased() == preset.hex.uppercased() {
                                            Circle()
                                                .strokeBorder(Color.white, lineWidth: 2.6)
                                                .frame(width: 38, height: 38)
                                            Image(systemName: "checkmark")
                                                .font(.system(size: 14, weight: .bold))
                                                .foregroundStyle(.white)
                                        }
                                    }

                                    Text(preset.name)
                                        .font(.caption2.weight(.medium))
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(preset.name)
                        }
                    }
                    .padding(.vertical, 4)

                    Divider().padding(.vertical, 4)

                    ColorPicker(selection: $customColor, supportsOpacity: false) {
                        HStack(spacing: 10) {
                            Image(systemName: "paintpalette.fill")
                                .foregroundStyle(Color.adaptiveAccent(colorScheme))
                                .font(.body)
                            Text("自定义调色盘")
                                .font(.subheadline.weight(.medium))
                        }
                    }
                    .onChange(of: customColor) { _, newColor in
                        theme.selectCustomColor(newColor)
                    }

                    if theme.selectedHex.uppercased() != AppTheme.presets[0].hex.uppercased() {
                        Button {
                            theme.resetToDefault()
                            customColor = AppTheme.presets[0].color
                        } label: {
                            HStack {
                                Spacer()
                                Text("恢复默认翡翠绿")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(Color.adaptiveAccent(colorScheme))
                                Spacer()
                            }
                        }
                        .padding(.top, 4)
                    }
                }
                .padding(.vertical, 6)
            } header: {
                Text("主题强调色")
            } footer: {
                Text("强调色会实时作用于首页 GitHub 热力图、筛选胶囊、分类标签与发布按钮；整体背景与卡片保持温润克制的中性层次。")
            }
        }
        .scrollContentBackground(.hidden)
        .appPageBackground()
        .appNavigationTitle("外观与主题色")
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
