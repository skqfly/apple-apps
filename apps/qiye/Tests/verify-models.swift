import Foundation

// URL-only dependency used by BlogPost; production networking is exercised separately.
enum GitHubRepository { static let websiteURL = URL(string: "https://mmddskq.top")! }

private struct VerificationFailure: Error { let reason: String }
private func expect(_ condition: @autoclosure () -> Bool, _ reason: String) throws {
    if !condition() { throw VerificationFailure(reason: reason) }
}

@main struct VerifyModels {
    static func main() async throws {
        let oldMedia = "https://mmddskq.top/trilium-media/a%20b.webp?v=2#photo"
        let newMedia = "https://mmddskq.top/media/a%20b.webp?v=2#photo"
        try expect(WebsiteMedia.currentSource(oldMedia) == newMedia, "Legacy URL lost its filename, query or fragment")
        try expect(WebsiteMedia.currentSource("/trilium-media/a.webp") == "/media/a.webp", "Root-relative media was not migrated")
        try expect(WebsiteMedia.currentSource("https://example.org/trilium-media/a.webp") == "https://example.org/trilium-media/a.webp",
                   "External media URL must be preserved")
        try expect(WebsiteMedia.currentSource("file:///trilium-media/a.webp") == "file:///trilium-media/a.webp",
                   "Local draft URL must be preserved")
        let paths = ["public/media/a b.webp", "public/trilium-media/a b.webp"]
        try expect(WebsiteMedia.storedPaths(for: URL(string: newMedia)!) == paths, "New URL must find the legacy offline snapshot")
        try expect(WebsiteMedia.storedPaths(for: URL(string: oldMedia)!) == paths, "Legacy URL must prefer a new offline snapshot")

        let html = """
        <td id="day-a" data-level="0" data-date="2026-01-01"></td>
        <td id="day-b" data-level="2" data-date="2026-01-02"></td>
        <td id="day-c" data-level="4" data-date="2026-01-03"></td>
        <tool-tip for="day-a">No contributions on January 1st.</tool-tip>
        <tool-tip for="day-b">1 contribution on January 2nd.</tool-tip>
        <tool-tip for="day-c">1,234 contributions on January 3rd.</tool-tip>
        """
        let days = try ContributionHTMLParser.parse(html)
        try expect(days.count == 3, "Dated contribution cells were lost")
        try expect(days.map(\.count) == [0, 1, 1234], "Contribution tooltip counts parsed incorrectly")
        let calendar = try DashboardContributions(days: days, source: .publicHTML)
        try expect(calendar.total == 1235, "Contribution total is incorrect")
        try expect(calendar.weeks.allSatisfy { $0.days.count == 7 }, "Calendar weeks need seven rows")
        let absent = try ContributionHTMLParser.parse("<td data-level='0' data-date='2026-01-01'></td>")
        let unknown = try DashboardContributions(days: absent, source: .publicHTML)
        try expect(unknown.total == nil, "Missing tooltips must not fabricate a zero count")
        do {
            _ = try DashboardContributions(days: [days[0], days[2]], source: .publicHTML)
            throw VerificationFailure(reason: "Calendar accepted a missing date")
        } catch is DashboardFailure { }
        do {
            _ = try DashboardContributions(days: [days[0], days[0]], source: .publicHTML)
            throw VerificationFailure(reason: "Calendar accepted duplicate dates")
        } catch is DashboardFailure { }
        let formatter = DashboardDates.dayFormatter()
        let sunday = formatter.date(from: "2026-01-04")!
        let activityDays = [2, 3, 7, 1, 0, 4, 1, 4, 2, 0].enumerated().map { offset, count in
            let date = DashboardDates.calendar.date(byAdding: .day, value: offset, to: sunday)!
            return DashboardContributionDay(id: formatter.string(from: date), date: date,
                level: count > 0 ? 1 : 0, count: count)
        }
        let activity = try DashboardContributions(days: activityDays, source: .graphQL)
        try expect(activity.currentStreak == 4, "A quiet day in progress must retain yesterday's streak")
        try expect(activity.weekTotals.current == 6 && activity.weekTotals.previous == 12,
                   "Current week must compare with the same days in the previous week")
        let publicDays = activityDays.map { DashboardContributionDay(id: $0.id, date: $0.date,
            level: $0.level, count: nil) }
        let publicActivity = try DashboardContributions(days: publicDays, source: .publicHTML)
        try expect(publicActivity.currentStreak == 4 && publicActivity.weekTotals.current == nil,
                   "Contribution levels can establish streaks but cannot supply exact totals")

        let leapNow = formatter.date(from: "2024-03-01")!
        let range = DashboardDates.range(now: leapNow)
        try expect(DashboardDates.calendar.dateComponents([.day], from: range.start, to: range.end).day == 365,
                   "Rolling-year range lost leap day")
        let running = DashboardWorkflowRun(id: 1, name: "Build", displayTitle: nil,
            status: "in_progress", conclusion: nil, headBranch: "main",
            htmlURL: URL(string: "https://github.com")!, updatedAt: .now, runNumber: 1)
        try expect(running.state.label == "运行中", "Pending workflow must not be marked successful")
        let markdown = """
        ---
        title: "文章 #1"
        pubDate: 2026-11-07
        description: >
          第一行摘要
          第二行摘要
        image: {"url":"/photos/example.jpg","alt":"封面"}
        ---
        # 正文
        保留 Markdown 正文。
        """
        let post = BlogPost.parse(markdown, path: "src/content/posts/example.md")
        try expect(post.title == "文章 #1", "Quoted frontmatter title changed")
        try expect(post.description == "第一行摘要 第二行摘要", "Folded YAML description changed")
        try expect(post.body.hasPrefix("# 正文"), "Frontmatter leaked into article body")
        try expect(post.imageURL?.absoluteString == "https://mmddskq.top/photos/example.jpg", "Relative article images resolved incorrectly")

        let slug = BlogPost.sanitizeSlug("Hello Astro & LaTeX 2026!", fallbackDate: post.date)
        try expect(slug == "hello-astro-latex-2026", "Slug sanitization produced unexpected value: \(slug)")
        let cjkSlug = BlogPost.sanitizeSlug("纯中文标题", fallbackDate: post.date)
        try expect(cjkSlug.hasPrefix("post-2026-11-07-"), "CJK-only title must fall back to dated slug: \(cjkSlug)")
        let serialized = post.serializedMarkdown()
        try expect(serialized.contains("pubDate: 2026-11-07\n"), "Astro schema requires unquoted YYYY-MM-DD pubDate")
        try expect(serialized.contains("image: {"), "Astro schema requires image object frontmatter")
        let reparsed = BlogPost.parse(serialized, path: post.path)
        try expect(reparsed.title == post.title && reparsed.description == post.description && reparsed.imageURL == post.imageURL,
                   "Serialized BlogPost did not round-trip cleanly")

        let taggedMarkdown = """
        ---
        title: "标签测试"
        pubDate: 2026-12-03
        description: "测试 YAML 数组与块列表标签"
        author: "skqfly"
        category: "Linux"
        tags:
          - SwiftUI
          - 计算数学
          - swiftui
        image: {"url":"/logo.svg","alt":"logo"}
        ---
        > [!TIP]
        > 测试提示卡片
        """
        let taggedPost = BlogPost.parse(taggedMarkdown, path: "src/content/posts/tagged.md")
        try expect(taggedPost.tags == ["SwiftUI", "计算数学"], "YAML block tags did not deduplicate cleanly: \(taggedPost.tags)")
        let serializedTagged = taggedPost.serializedMarkdown()
        try expect(serializedTagged.contains("tags: [\"SwiftUI\", \"计算数学\"]"), "Serialized tags missing: \(serializedTagged)")
        let roundTripTagged = BlogPost.parse(serializedTagged, path: taggedPost.path)
        try expect(roundTripTagged.tags == ["SwiftUI", "计算数学"], "Inline JSON tags did not round-trip cleanly")
        print("PASS: contribution parsing, missing counts, calendar gaps/duplicates/leap day, workflow state, article frontmatter, tags, serialization and images")
    }
}
