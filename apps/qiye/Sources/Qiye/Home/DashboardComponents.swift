import SwiftUI

// Cohesive monochrome palette aligned with the app's global design.
enum DashboardStyle {
    static func background(_ scheme: ColorScheme) -> Color {
        Color.appBackground
    }

    static func surface(_ scheme: ColorScheme) -> Color {
        Color.appSurface
    }

    static func accent(_ scheme: ColorScheme) -> Color {
        Color.adaptiveAccent(scheme)
    }

    static func outline(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color.white.opacity(0.08)
            : Color.black.opacity(0.06)
    }

    /// Deliberate 5-step architectural monochrome ink ramp for activity visualizations.
    static func heatmapTile(_ level: Int, scheme: ColorScheme) -> Color {
        let clamped = min(max(level, 0), 4)
        if scheme == .dark {
            switch clamped {
            case 0: return Color(red: 31.0 / 255.0, green: 31.0 / 255.0, blue: 36.0 / 255.0)   // #1F1F24
            case 1: return Color(red: 58.0 / 255.0, green: 58.0 / 255.0, blue: 66.0 / 255.0)   // #3A3A42
            case 2: return Color(red: 108.0 / 255.0, green: 108.0 / 255.0, blue: 118.0 / 255.0) // #6C6C76
            case 3: return Color(red: 180.0 / 255.0, green: 180.0 / 255.0, blue: 190.0 / 255.0) // #B4B4BE
            default: return Color(red: 242.0 / 255.0, green: 242.0 / 255.0, blue: 247.0 / 255.0) // #F2F2F7
            }
        } else {
            switch clamped {
            case 0: return Color(red: 239.0 / 255.0, green: 239.0 / 255.0, blue: 242.0 / 255.0) // #EFEFF2
            case 1: return Color(red: 207.0 / 255.0, green: 207.0 / 255.0, blue: 214.0 / 255.0) // #CFCFD6
            case 2: return Color(red: 142.0 / 255.0, green: 142.0 / 255.0, blue: 150.0 / 255.0) // #8E8E96
            case 3: return Color(red: 72.0 / 255.0, green: 72.0 / 255.0, blue: 79.0 / 255.0)    // #48484F
            default: return Color(red: 20.0 / 255.0, green: 20.0 / 255.0, blue: 23.0 / 255.0)   // #141417
            }
        }
    }

    static func liveOnlineDot(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.25, green: 0.80, blue: 0.54)
            : Color(red: 0.16, green: 0.68, blue: 0.44)
    }
}

struct DashboardCard<Content: View>: View {
    let title: String
    let symbol: String
    let isLoading: Bool
    @ViewBuilder let content: Content
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Label(title, systemImage: symbol == "github-mark" ? "chart.dots.scatter" : symbol)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                if isLoading {
                    ProgressView().controlSize(.small)
                        .accessibilityLabel("正在更新\(title)")
                }
            }
            content
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .collectionSurface(radius: 20)
    }
}

struct DashboardErrorNote: View {
    let message: String
    var showsPrevious = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(message, systemImage: "exclamationmark.circle")
            if showsPrevious {
                Text("正在显示上次成功获取的数据。")
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}

struct DashboardWorkflowRow: View {
    let run: DashboardWorkflowRun
    var embeddedInForm = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 12))

        let rowLink = Link(destination: run.htmlURL) {
            layout {
                VStack(alignment: .leading, spacing: 3) {
                    Text(run.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 5) { metadata }
                            .fixedSize(horizontal: true, vertical: false)
                        VStack(alignment: .leading, spacing: 2) { metadata }
                    }
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 6) {
                    statusPill
                    if embeddedInForm {
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.tertiary)
                            .accessibilityHidden(true)
                    }
                }
            }
            .frame(maxWidth: .infinity, minHeight: embeddedInForm ? 44 : 48, alignment: .leading)
            .padding(.horizontal, embeddedInForm ? 0 : 16)
            .padding(.vertical, embeddedInForm ? 3 : 10)
            .contentShape(Rectangle())
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint("在 GitHub 打开工作流运行详情")

        if embeddedInForm {
            rowLink
        } else {
            rowLink.buttonStyle(CollectionPressStyle())
        }
    }

    private var statusPill: some View {
        HStack(spacing: 4) {
            Image(systemName: run.state.symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(run.state.tint(colorScheme))
            Text(run.state.label)
                .font(.caption.weight(.medium))
                .foregroundStyle(.primary)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(
            Color.primary.opacity(colorScheme == .dark ? 0.09 : 0.05),
            in: Capsule()
        )
        .fixedSize(horizontal: true, vertical: false)
    }

    @ViewBuilder
    private var metadata: some View {
        Text("#\(run.runNumber)")
        Text("·")
        Text(run.headBranch ?? "分支未知")
        Text("·")
        Text(run.updatedAt, style: .relative)
    }
}

extension DashboardRunState {
    func tint(_ scheme: ColorScheme) -> Color {
        switch self {
        case .success, .running:
            return Color.adaptiveAccent(scheme)
        case .failure, .timedOut:
            return scheme == .dark ? Color.actionDestructiveOnDark : Color.actionDestructive
        case .queued, .waiting, .actionRequired:
            return .secondary
        default:
            return .secondary
        }
    }

    var color: Color {
        switch self {
        case .success: return Color.appAccent
        case .failure, .timedOut: return Color.actionDestructive
        case .running: return Color.appAccent
        case .queued, .waiting, .actionRequired: return .secondary
        default: return .secondary
        }
    }
}
