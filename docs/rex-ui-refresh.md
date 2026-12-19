# 栖页 × Rex · UI 改版笔记

目标：把 Rex 1.2 的 UI 设计语言，落到栖页（Qiye）现有 SwiftUI 实现上。
依据：`E:\code\rea\analysis\docs\03-design-system.md`、`07-design-notes.md`、`08-navigation-and-settings.md`。

## 先对了下两边的底子（不用改的）

- 栖页是 iOS 17+ 原生 SwiftUI，已有 iOS 26 的 Liquid Glass 顶栏胶囊与 glass filter pill。
- 配色本来就是 Apple 单色强调色 `#141417`（浅）/ `#F2F2F7`（深），与 Rex 的 accent 一致。
- 标题：`appNavigationTitle` 已做「左侧大标题 + 隐藏原生居中文案」，和 Rex 的 leading heading 一个路子。
- 形状：卡片圆角 20、胶囊 16、内边距 16——已在 design-tokens.json 里 token 化，和 Rex 的 plate 基本同档。

## Rex 身上还缺的三件事（这次改的）

### 1. 氛围（Atmosphere）——Rex 的「先铺氛围，再上材质」

Rex 的 `RexDesign.AtmosphereView` 有 `backgroundView / gradientView / backgroundOpacity / lightBaseAlpha / darkBaseAlpha`：
一张底，一层渐变，亮/暗两套 alpha。

栖页原来 `appPageBackground()` 只有 `Color.appBackground` 一张平色底。现在新增
`Sources/Qiye/Design/AtmosphereView.swift`：

- 右上冷调 LinearGradient + 左下暖调 RadialGradient；
- 亮色 `lightBaseAlpha = 0.42`，深色 `darkBaseAlpha = 0.30`；
- 尊重 `accessibilityReduceTransparency`（开启后自动退回纯色底）；
- `allowsHitTesting(false)` + `accessibilityHidden(true)`，不影响交互和 VoiceOver。

`AppPalette.swift` 的 `appPageBackground()` 改为 `background { AtmosphereView() }`，
21 处 .appPageBackground() 调用点自动生效（不用逐屏改）。

### 2. 表面（Surface）——Rex 的 MaterialBackdrop / `--card-border` 质感

Rex 的 CSS token 是 `--card-border: rgba(0,0,0,.05)` / dark `rgba(255,255,255,.1)`，
表面是一层有高光的材质，而不是一块死白。

`CollectionStyle.swift` 的 `CollectionSurfaceModifier` 现在：

- 在 `Color.appSurface` 上叠一层 topLeading → bottomTrailing 的细白/冷色 **sheen**（深色 5% 白，浅色 55% 的淡蓝白）；
- 描边改为 Rex 的 5% / 10%（原来 5.5% / 6.5%）；
- 阴影提一点：radius 8 → 12，y 2 → 4，浅色 2.8% → 4.5%，深色给 22% 黑（原来无阴影）。

`Design/design-tokens.json` 的 `color/border/surface` 两个值已同步改写。
`collectionSurface(...)` 的所有调用点（20 处）自动生效。

### 3. 动效手感

`CollectionPressStyle` 已有 scale .985 / opacity .86 + 手感 spring（0.22,1,0.36,1）——和 Rex 的 PressScale 同一套语言，未动。

## 还没做（下一步，值得但风险更高）

- 首页的 editorial banner 用「大图 + 渐隐」的 backdrop-feature 式 hero（需要改 CollectionsScreen 的 spotlight）。
- 设置页按 Rex 的 `RexSettingsRoute` 重组分组（24 个 route 现有 31 字段，只建议结构，不动数据）。
- 给列表卡片加 Rex 的 `usesSectionBackground` 分区玻璃底。

## 验证

本机是 Windows，没有 Xcode/simulator/swiftc，无法本地编译。改动只用到
SwiftUI 的 `background(content:)` / `LinearGradient` / `RadialGradient` / `@Environment(\.accessibilityReduceTransparency)`。
推上 main 后由 `.github/workflows/build.yml` 的 macos-26 runner 编译并截图。
