import SwiftUI

struct ContributionCalendarView: View {
    let calendar: DashboardContributions
    var isLoading = false
    var compact = false
    var embeddedInForm = false
    @State private var selectedDayID: String?
    @State private var visibleWeekID: String?
    @State private var selectedYear: Int?
    @State private var showsYearMenu = false
    @ScaledMetric(relativeTo: .caption) private var scaledTileSize: CGFloat = 12
    @ScaledMetric(relativeTo: .caption2) private var monthLabelHeight: CGFloat = 15
    @ScaledMetric(relativeTo: .caption2) private var monthLabelWidth: CGFloat = 30
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    private let gap: CGFloat = 3.2
    private let tileCornerRadius: CGFloat = 2.8

    private var tileSize: CGFloat {
        dynamicTypeSize.isAccessibilitySize ? max(44, scaledTileSize) : scaledTileSize
    }

    private var availableYears: [Int] {
        let years = calendar.days.map { DashboardDates.calendar.component(.year, from: $0.date) }
        let set = Array(Set(years)).sorted(by: >)
        return set.isEmpty ? [2026] : set
    }

    private var displayedYear: Int {
        selectedYear ?? DashboardDates.calendar.component(.year, from: calendar.endDate)
    }

    private var selectedDay: DashboardContributionDay? {
        guard let selectedDayID else { return nil }
        return calendar.days.first { $0.id == selectedDayID }
    }

    var body: some View {
        Group {
            if embeddedInForm {
                VStack(alignment: .leading, spacing: 16) {
                    studioHeader

                    calendarGrid
                        .environment(\.layoutDirection, .leftToRight)

                    legendFooter
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                VStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 14) {
                        if compact {
                            compactHeader
                        } else {
                            fullHeader
                        }

                        calendarGrid
                            .environment(\.layoutDirection, .leftToRight)

                        legendFooter
                    }
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .collectionSurface(radius: 20)

                    if !compact {
                        recentActivity
                    }
                }
            }
        }
        .overlay(alignment: .topTrailing) {
            MotionAnchoredMenuOverlay(
                isPresented: $showsYearMenu,
                origin: .topTrailing,
                topInset: embeddedInForm ? 28 : 38,
                horizontalInset: 0,
                width: 176
            ) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        MotionMenuSectionHeader(title: "切换年份")
                        ForEach(availableYears, id: \.self) { year in
                            MotionMenuRowButton(
                                title: "\(year) 年",
                                systemImage: "calendar",
                                isSelected: displayedYear == year
                            ) {
                                Haptics.selection()
                                showsYearMenu = false
                                scrollTo(year: year)
                            }
                        }
                        Divider().padding(.vertical, 3)
                        MotionMenuRowButton(title: "回到最新", systemImage: "arrow.clockwise") {
                            Haptics.medium()
                            showsYearMenu = false
                            selectedYear = nil
                            withAnimation(MotionTokens.shared.listAnimation(reduceMotion: reduceMotion)) {
                                visibleWeekID = calendar.weeks.last?.id
                            }
                        }
                        Link(destination: DashboardService.profileURL) {
                            HStack(spacing: 10) {
                                Image(systemName: "arrow.up.right")
                                    .font(.system(size: 13.5, weight: .medium))
                                    .frame(width: 18)
                                Text("在 GitHub 中查看")
                                    .font(.subheadline)
                                Spacer()
                            }
                            .foregroundStyle(.primary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                        }
                    }
                }
                .frame(maxHeight: embeddedInForm ? 156 : 260)
            }
        }
        .overlay(alignment: .top) {
            if let day = selectedDay {
                MotionTooltipBubble(isVisible: selectedDay != nil, fromTop: false) {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(Self.dateFormatter.string(from: day.date))
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.primary)
                            Text(dayCountText(day))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 4)
                        Button {
                            withAnimation(MotionTokens.shared.exitAnimation(for: .tooltip, reduceMotion: reduceMotion)) {
                                selectedDayID = nil
                            }
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.secondary)
                                .frame(width: 24, height: 24)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("关闭日期详情")
                    }
                    .padding(.horizontal, 13)
                    .padding(.vertical, 10)
                }
                .id(day.id)
                .padding(.top, 42)
                .transition(.opacity)
            }
        }
    }

    // MARK: - Swiss Editorial Headers

    private var compactHeader: some View {
        let totals = calendar.weekTotals
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 12))

        return layout {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text("GitHub 活跃")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    if isLoading {
                        ProgressView().controlSize(.mini)
                            .accessibilityLabel("正在更新贡献活动")
                    }
                }

                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    if let total = calendar.total {
                        Text(total.formatted())
                            .font(.title.bold().monospacedDigit())
                            .tracking(-0.5)
                            .foregroundStyle(.primary)
                        Text("次贡献")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(.secondary)
                    } else {
                        Text("\(calendar.currentStreak)")
                            .font(.title.bold().monospacedDigit())
                            .tracking(-0.5)
                            .foregroundStyle(.primary)
                        Text("天连续")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                }

                compactSubMetrics(weekCurrent: totals.current)
            }
            .accessibilityElement(children: .combine)
            .frame(maxWidth: .infinity, alignment: .leading)

            yearMenuButton
        }
    }

    @ViewBuilder
    private func compactSubMetrics(weekCurrent: Int?) -> some View {
        HStack(spacing: 6) {
            if let current = weekCurrent {
                Text("本周 +\(current.formatted())")
                    .fontWeight(.semibold)
                    .foregroundStyle(.primary)
                Text("·")
                    .foregroundStyle(.tertiary)
            }
            if calendar.total != nil {
                Text("连续 \(calendar.currentStreak) 天")
                    .foregroundStyle(.secondary)
            } else {
                Text("近一年")
                    .foregroundStyle(.secondary)
            }
        }
        .font(.caption.monospacedDigit())
        .lineLimit(1)
    }

    private var studioHeader: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 8) {
                Text("skqfly · 近一年")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)

                Spacer(minLength: 8)

                yearMenuButton
            }

            metricsRow
        }
    }

    private var fullHeader: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 8) {
                Text("贡献活动")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .accessibilityAddTraits(.isHeader)

                if isLoading {
                    ProgressView().controlSize(.mini)
                        .accessibilityLabel("正在更新贡献活动")
                }

                Spacer(minLength: 8)

                yearMenuButton
            }

            metricsRow
        }
    }

    private var metricsRow: some View {
        let totals = calendar.weekTotals
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 12))

        return layout {
            VStack(alignment: .leading, spacing: 3) {
                if let total = calendar.total {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(total.formatted())
                            .font(.largeTitle.bold().monospacedDigit())
                            .tracking(-0.7)
                            .foregroundStyle(.primary)
                        Text("次贡献")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                    Text("当前连续 \(calendar.currentStreak) 天")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text("\(calendar.currentStreak)")
                            .font(.largeTitle.bold().monospacedDigit())
                            .tracking(-0.7)
                            .foregroundStyle(.primary)
                        Text("天连续")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                    Text("当前连续活跃")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: dynamicTypeSize.isAccessibilitySize ? .leading : .trailing, spacing: 3) {
                Text("本周贡献")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let current = totals.current {
                    Text(current.formatted())
                        .font(.title3.bold().monospacedDigit())
                        .foregroundStyle(Color.adaptiveAccent(colorScheme))
                    if let previous = totals.previous {
                        let difference = current - previous
                        Text("较上周 \(difference > 0 ? "+" : "")\(difference.formatted())")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Text("—")
                        .font(.title3.bold())
                        .foregroundStyle(.tertiary)
                }
            }
            .accessibilityElement(children: .combine)
        }
    }

    private var legendFooter: some View {
        HStack(spacing: 8) {
            Text(embeddedInForm ? "左右滑动 · 点击方块查看详情" : "近一年 · 点击方块查看详情")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .lineLimit(1)

            Spacer(minLength: 8)

            HStack(spacing: 3.5) {
                Text("少")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.tertiary)
                ForEach(0..<5, id: \.self) { level in
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(tileFill(level))
                        .frame(width: 8.5, height: 8.5)
                }
                Text("多")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.tertiary)
            }
            .accessibilityHidden(true)
        }
        .padding(.top, 2)
    }

    // MARK: - Recent 7 Days (Full Studio Mode)

    private var recentActivity: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 6))

        return VStack(alignment: .leading, spacing: 10) {
            Text("最近 7 天")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            layout {
                ForEach(calendar.days.suffix(7)) { day in
                    let isAccessibilitySize = dynamicTypeSize.isAccessibilitySize
                    let dayLayout = isAccessibilitySize
                        ? AnyLayout(HStackLayout(spacing: 8))
                        : AnyLayout(VStackLayout(spacing: 5))

                    dayLayout {
                        Text(day.count.map { $0.formatted() } ?? "—")
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(day.hasActivity ? Color.adaptiveOnAccent(colorScheme) : Color.secondary)
                            .padding(.horizontal, 4)
                            .frame(minWidth: 32, minHeight: 32)
                            .background(
                                day.hasActivity ? Color.adaptiveAccent(colorScheme) : tileFill(0),
                                in: Capsule()
                            )
                        Text(Self.weekdayFormatter.string(from: day.date))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: isAccessibilitySize ? .leading : .center)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(dayAccessibility(day))
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .collectionSurface(radius: 20)
    }

    // MARK: - Monochrome Year Capsule

    private var yearMenuButton: some View {
        Button {
            Haptics.light()
            showsYearMenu.toggle()
        } label: {
            HStack(spacing: 4) {
                Text(verbatim: "\(displayedYear)")
                    .font(.caption.weight(.semibold).monospacedDigit())
                Image(systemName: "chevron.down")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(showsYearMenu ? 180 : 0))
                    .animation(MotionTokens.shared.tooltipAnimation(reduceMotion: reduceMotion), value: showsYearMenu)
            }
            .foregroundStyle(Color.primary)
            .padding(.horizontal, 10)
            .padding(.vertical, 5.5)
            .background(
                Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.05),
                in: Capsule()
            )
            .overlay {
                Capsule()
                    .strokeBorder(
                        colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.05),
                        lineWidth: 0.5
                    )
                    .allowsHitTesting(false)
            }
            .frame(minHeight: compact ? 28 : 34)
            .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("选择年份，当前为 \(displayedYear) 年")
    }

    // MARK: - Calendar Grid

    private var calendarGrid: some View {
        GeometryReader { geometry in
            let availableWidth = max(tileSize, geometry.size.width)
            let weekCount = min(calendar.weeks.count, max(1, Int((availableWidth + gap) / (tileSize + gap))))
            let gridWidth = CGFloat(weekCount) * (tileSize + gap) - gap

            VStack(alignment: .leading, spacing: gap + 1.5) {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: gap) {
                        ForEach(calendar.weeks) { week in
                            weekColumn(week).id(week.id)
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollTargetBehavior(.viewAligned)
                .scrollPosition(id: $visibleWeekID, anchor: .leading)
                .frame(width: gridWidth, height: 7 * tileSize + 6 * gap)
                .onChange(of: calendar.endDate, initial: true) {
                    selectedDayID = nil
                    showRecentWeeks(weekCount)
                }
                .onChange(of: weekCount) {
                    showRecentWeeks(weekCount)
                }
                monthHeader(weekCount: weekCount, width: gridWidth)
            }
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .frame(height: monthLabelHeight + 7 * tileSize + 7 * gap + 1.5)
    }

    private func showRecentWeeks(_ count: Int) {
        visibleWeekID = calendar.weeks.dropFirst(max(0, calendar.weeks.count - count)).first?.id
    }

    private func scrollTo(year: Int) {
        selectedYear = year
        if let targetWeek = calendar.weeks.first(where: { week in
            week.days.contains { day in
                guard let day else { return false }
                return DashboardDates.calendar.component(.year, from: day.date) == year
            }
        }) {
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.3)) {
                visibleWeekID = targetWeek.id
            }
        }
    }

    private func monthHeader(weekCount: Int, width: CGFloat) -> some View {
        let firstIndex = calendar.weeks.firstIndex { $0.id == visibleWeekID }
            ?? max(0, calendar.weeks.count - weekCount)
        let weeks = Array(calendar.weeks.dropFirst(firstIndex).prefix(weekCount))

        let labels = weeks.enumerated().compactMap { index, week -> (index: Int, text: String, x: CGFloat)? in
            let monthIndex: Int?
            if let firstDay = week.days.compactMap({ $0 }).first {
                let dayOfMonth = DashboardDates.calendar.component(.day, from: firstDay.date)
                if dayOfMonth <= 7 || index == 0 {
                    let m = DashboardDates.calendar.component(.month, from: firstDay.date)
                    monthIndex = m - 1
                } else {
                    monthIndex = nil
                }
            } else {
                monthIndex = nil
            }
            guard let monthIndex else { return nil }
            let text = "\(monthIndex + 1)月"
            return (index, text, min(CGFloat(index) * (tileSize + gap), max(0, width - monthLabelWidth)))
        }

        let visibleLabels = labels.reversed().reduce(into: [(index: Int, text: String, x: CGFloat)]()) { result, label in
            if result.last.map({ $0.x - label.x >= monthLabelWidth + gap }) ?? true {
                result.append(label)
            }
        }

        return ZStack(alignment: .topLeading) {
            ForEach(visibleLabels, id: \.index) { label in
                Text(label.text)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                    .frame(width: monthLabelWidth, height: monthLabelHeight, alignment: .leading)
                    .offset(x: label.x)
            }
        }
        .frame(width: width, height: monthLabelHeight, alignment: .topLeading)
        .accessibilityHidden(true)
    }

    private func weekColumn(_ week: DashboardContributionWeek) -> some View {
        VStack(alignment: .leading, spacing: gap) {
            ForEach(0..<7) { index in
                if let day = week.days[index] {
                    Button {
                        Haptics.selection()
                        withAnimation(MotionTokens.shared.tooltipAnimation(reduceMotion: reduceMotion)) {
                            selectedDayID = (selectedDayID == day.id ? nil : day.id)
                        }
                    } label: {
                        RoundedRectangle(cornerRadius: tileCornerRadius, style: .continuous)
                            .fill(tileFill(day.level))
                            .overlay {
                                RoundedRectangle(cornerRadius: tileCornerRadius, style: .continuous)
                                    .strokeBorder(Color.primary, lineWidth: selectedDayID == day.id ? 1.5 : 0)
                            }
                            .frame(width: tileSize, height: tileSize)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(dayAccessibility(day))
                } else {
                    Color.clear.frame(width: tileSize, height: tileSize)
                        .accessibilityHidden(true)
                }
            }
        }
    }

    private func tileFill(_ level: Int) -> Color {
        DashboardStyle.heatmapTile(level, scheme: colorScheme)
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DashboardDates.dayFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy年M月d日，EEEE"
        return formatter
    }()

    private static let weekdayFormatter: DateFormatter = {
        let formatter = DashboardDates.dayFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "EEE"
        return formatter
    }()

    private func dayCountText(_ day: DashboardContributionDay) -> String {
        if let count = day.count { return "\(count.formatted()) 次贡献" }
        return "贡献强度 \(day.level) 级，次数未提供"
    }

    private func dayAccessibility(_ day: DashboardContributionDay) -> String {
        "\(Self.dateFormatter.string(from: day.date))，\(dayCountText(day))"
    }
}

/// Native grouped-form companion row showing the trailing 7 days of GitHub activity
/// right below `ContributionCalendarView` inside Publish Studio (`HomeScreen`).
struct ContributionRecentDaysRow: View {
    let calendar: DashboardContributions
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.colorScheme) private var colorScheme

    private var recentDays: [DashboardContributionDay] {
        Array(calendar.days.suffix(7))
    }

    private var sevenDayTotal: Int? {
        let counts = recentDays.compactMap(\.count)
        guard counts.count == recentDays.count, !counts.isEmpty else { return nil }
        return counts.reduce(0, +)
    }

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 6))

        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 8) {
                Text("最近 7 天")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityAddTraits(.isHeader)

                Spacer(minLength: 8)

                if let total = sevenDayTotal {
                    Text("共 \(total.formatted()) 次")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
            }

            layout {
                ForEach(recentDays) { day in
                    let isAccessibilitySize = dynamicTypeSize.isAccessibilitySize
                    let dayLayout = isAccessibilitySize
                        ? AnyLayout(HStackLayout(spacing: 8))
                        : AnyLayout(VStackLayout(spacing: 5))

                    dayLayout {
                        Text(day.count.map { $0.formatted() } ?? "—")
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(day.hasActivity ? Color.adaptiveOnAccent(colorScheme) : Color.secondary)
                            .padding(.horizontal, 4)
                            .frame(minWidth: 32, minHeight: 32)
                            .background(
                                day.hasActivity
                                    ? Color.adaptiveAccent(colorScheme)
                                    : DashboardStyle.heatmapTile(0, scheme: colorScheme),
                                in: Capsule()
                            )
                        Text(Self.weekdayFormatter.string(from: day.date))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: isAccessibilitySize ? .leading : .center)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(dayAccessibility(day))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DashboardDates.dayFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy年M月d日，EEEE"
        return formatter
    }()

    private static let weekdayFormatter: DateFormatter = {
        let formatter = DashboardDates.dayFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "EEE"
        return formatter
    }()

    private func dayAccessibility(_ day: DashboardContributionDay) -> String {
        let countText = day.count.map { "\($0.formatted()) 次贡献" } ?? "贡献强度 \(day.level) 级，次数未提供"
        return "\(Self.dateFormatter.string(from: day.date))，\(countText)"
    }
}
