# 栖页 × Rex 1.2 · UI 深度改版记录

目标：参考 `E:\code\rea\apps\rex-1.2` 的设计系统与 Widget 视觉语法，对栖页（Qiye）的**底层设计系统**与**首页**做旗舰级重构，并让其余页面通过共享材质、氛围与触感基础设施自动继承。

依据：`E:\code\rea\apps\rex-1.2\docs\03-design-system.md`、`04-home-layout-and-widgets.md`、`07-design-notes.md`、`08-navigation-and-settings.md` 以及 `TemplatePreviews/`（`app-backdrop-feature.html`、`app-poster-full.html`、`app-stack-wide.html`）。

---

## 一、底层设计系统升级（自动辐射全 App）

### 1. 视觉与交互偏好中心 — `Design/DesignPreferences.swift`
对齐 Rex `settings.interface` 与 `MaterialBackdropView.respectsReducedVisualEffects`：
- `atmosphereEnabled`（氛围背景开关）
- `reduceVisualEffects`（减弱视觉效果开关，自动与 iOS `accessibilityReduceTransparency` 取并集）
- `hapticsEnabled`（全局触感反馈开关，已接入 `Haptics` 全部反馈接口）

### 2. 多段层次氛围 — `Design/AtmosphereView.swift`
在原有冷暖双层基础上升级为 4 层柔和景深（保留 `lightBaseAlpha = 0.46` / `darkBaseAlpha = 0.34` 独立调优）：
- 右上冷调主光晕 + 左上轻盈柔雾（抬升顶栏与胶囊层次）+ 左下暖调光晕 + 底部轻压暗锚点；
- 开启「减弱视觉效果 / 关闭氛围背景 / 系统降低透明度」后自动退回纯净 `Color.appBackground`；
- 已为个人中心 `AccountScreen`、网站信息、外观与交互、关于栖页、备份与恢复等全部 Form 页面补齐 `.scrollContentBackground(.hidden).appPageBackground()` 透传。

### 3. 开关式分级材质系统 — `Design/MaterialBackdrop.swift`
参考 Rex `MaterialBackdropView`（18 字段开关面板）与 `PressScale / PressShadow / ListPlateCell`：
- `MaterialSurfaceLevel` 四档层级：`.subtle`（对齐 `--grouped-fill`）、`.surface`（磨砂釉面 + 0.5pt 顶部镜面高光边 + 5%/10% `--card-border` + 双层接触/环境阴影）、`.elevated`（旗舰焦点卡片深景深阴影 + 强化高光 rim）、`.glass`（iOS 26 原生 Liquid Glass + iOS 17–18 `.ultraThinMaterial` 回退）；
- `RexArtworkBorderModifier`（`.rexArtworkBorder(radius:)`）：对齐 Rex `.art::after` 的 1px 光学内描边；
- `PressPlateStyle` 与升级版 `CollectionPressStyle`：缩放 + 细微亮度压降 + 阴影下压收敛；
- `ListPlateContainer` / `ListPlateDivider`：为分组列表提供 Rex Plate 模型组件；
- `CollectionStyle.swift` 的 `.collectionSurface()` 已统一委托至 `MaterialBackdropModifier(level: .surface)`，博客、说说、图片、工作台等全部既有调用点自动继承。

### 4. 全局浮层与 Toast 栈 — `Design/OverlayToast.swift`
对齐 Rex `OverlayHostView` + `ToastStore` + `ToastKind`（5 语气）× `ToastLayout`（3 版式）：
- 单一 `OverlayHostView` 挂载在 `AppNavigationView` 顶层（非阻塞点击穿透，最多同时显示 2 条）；
- 支持语义图标徽章、双行详情文案、快捷操作胶囊按钮（如「去推送」）、以及上滑手势关闭（`DragGesture`）；
- 首页保存文章/说说、导入照片、一键推送的结果提示全部告别原生 `.alert("操作提示")`，切换为顶部玻璃 Toast。

---

## 二、首页 Rex Widget 体系重构

新增 `Home/RexHomeWidgets.swift` 并重构 `Home/CollectionsScreen.swift`，形成「**脉搏栏 → 电影感 Hero → 轻玻璃创作条 → 引文叠图说说 → 无框胶片横滑轨 → 双列斜切目录卡**」的交替呼吸节奏：

1. **顶部脉搏栏与待推 Hero**：三层光环在线状态点 + 精致玻璃状态胶囊（`home-studio-button`）+ 升级版 `.elevated` 待推送条（`home-one-tap-push`）。
2. **最新文章 · `RexBackdropFeatureHeroCard`**（`home-latest-blog`）：
   - 有封面时对齐 Rex `app-backdrop-feature.html`：236pt 全出血大图 + 顶部浅压暗 + **25° 对角暗角渐隐** + 顶栏磨砂深色分类/阅读时长徽章 + 左下高对比刊头排版 + 1px 暗底内描边与顶部镜面高光；
   - 无封面时降级为带氛围渐变与建筑感引号水印的 `.elevated` 刊头卡。
3. **快捷创作 · `RexQuickCreateDock`**（`home-quick-blog` / `home-quick-talk` / `home-quick-photo`）：
   - 上移至首屏 Hero 正下方，iOS 26 下使用 `GlassEffectContainer` 包裹 3 枚 `.glass` 交互胶囊，首屏触手可及。
4. **最近说说 · `RexLatestTalkCard`**（`home-latest-talk`）：
   - 左侧 2.5pt 渐变引文竖线 + 标签胶囊；多图时右侧呈现 `-8°` 错落叠角双图栈与暗底 `+N` 徽章。
5. **相册近影 · `RexPhotoRailSection`**（`home-photo-strip`）：
   - 对齐 Rex `app-poster-full.html`：去掉外框，使用 `.contentMargins(.horizontal, ...)` 实现全出血边缘窥视横滑胶片轨（132×166pt、12pt 圆角、1px 内描边）；
   - 单张卡片挂载 `.photoHeroSource`，轻点直接以微信式 Hero 动画呼出全屏 `PhotoLightboxCoordinator` 灯箱预览；标题栏胶囊与末尾「全部照片」卡片可直达图片墙。
6. **站点目录 · `RexDirectoryStackGrid`**（`collection-projects` / `collection-friends`）：
   - 对齐 Rex `app-stack-wide.html`：项目 / 友链双列并排玻璃卡片，右侧嵌入真实封面/头像构成的 `16°` 倾斜 2×2 迷你卡片堆叠，并通过柔和渐变蒙版保证左侧标题与数量徽章的高可读性。

---

## 三、外观与交互开关 & 未登录门禁页

- `Account/WebsiteSettingsScreen.swift`（`AppearanceSettingsScreen`）：页面升级为「外观与交互」，新增「视觉与交互」分组（氛围背景 / 减弱视觉效果 / 触感反馈），浅/深色预览卡片同步实时反映氛围开关状态。
- `Design/PublishProgressViews.swift`（`SignedOutGateView`）：精修为居中 `.elevated` 氛围门禁卡片 + 双光环图标徽章 + 能力标签 + 全宽胶囊按钮（保留 `signed-out-login-button`）。

---

## 四、验证说明

本机为 Windows 环境（无本地 Xcode / `swiftc`），已完成静态语法、符号引用、可用性守卫（`#available(iOS 26, *)`）、JSON 合法性以及全套 UITest `accessibilityIdentifier` 回归校验。推送至 `main` 后将由 `.github/workflows/build.yml` 的 `macos-26` + `Xcode 26.6` 完成真机归档编译与浅/深色模拟器截图验收。
