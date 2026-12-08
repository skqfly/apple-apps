import SwiftUI
import PhotosUI

@MainActor
struct TalkEditorSheet: View {
    let post: TalkPost?
    let library: ContentLibraryStore
    var existingTags: [String] = []
    let onSaved: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.offlineWebsite) private var offlineWebsite
    @Environment(\.localMediaResolver) private var localMediaResolver
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var content: String
    @State private var date: Date
    @State private var publishState: ContentStatusFilter
    @State private var kept: [TalkImage]
    @State private var added: [TalkImageDraft] = []
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var showCamera = false
    @State private var showPhotos = false
    @State private var showsAISettings = false
    @State private var showsCustomAI = false
    @State private var customAIInstruction = ""
    @State private var activeAIRequest: AIWritingRequest?
    @State private var newTagText = ""
    @State private var busy = false
    @State private var error: String?
    @State private var discard = false
    private let initialText: String
    private let initialPostState: ContentStatusFilter

    init(post: TalkPost?, library: ContentLibraryStore, existingTags: [String] = [], onSaved: @escaping () -> Void) {
        self.post = post
        self.library = library
        self.existingTags = existingTags
        self.onSaved = onSaved
        let existingState = post.map { library.stateOfTalk($0.id) } ?? .published
        _content = State(initialValue: post?.description ?? "")
        _date = State(initialValue: post?.date ?? .now)
        _publishState = State(initialValue: existingState == .deleted ? .unpublished : existingState)
        _kept = State(initialValue: post?.images ?? [])
        initialText = post?.description ?? ""
        initialPostState = existingState
    }

    private var remaining: Int { max(0, 9 - kept.count - added.count) }
    private var hasContent: Bool { !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !kept.isEmpty || !added.isEmpty }
    private var detectedTags: [String] { TalkPost.extractTags(from: content) }
    private var suggestedTags: [String] {
        let activeLower = Set(detectedTags.map { $0.lowercased() })
        return BlogPost.normalizeTags(existingTags + ["日常", "灵感", "摄影", "记录"])
            .filter { !activeLower.contains($0.lowercased()) }
    }
    private var dirty: Bool {
        content != initialText ||
        kept != (post?.images ?? []) ||
        !added.isEmpty ||
        date != (post?.date ?? date) ||
        publishState != initialPostState
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    TextEditor(text: $content)
                        .scrollContentBackground(.hidden)
                        .frame(minHeight: 168)
                        .overlay(alignment: .topLeading) {
                            if content.isEmpty {
                                Text("这一刻，想说点什么… 支持输入 #标签 分类记录")
                                    .foregroundStyle(.tertiary)
                                    .padding(.top, 8)
                                    .padding(.leading, 5)
                                    .allowsHitTesting(false)
                            }
                        }
                        .accessibilityLabel("说说正文")

                    // Detected & quick-insert #tags bar
                    tagRibbon

                    imageGrid

                    // Media & AI toolbar
                    HStack(spacing: 10) {
                        GlassActionGroup {
                            PhotosPicker(selection: $pickerItems, maxSelectionCount: max(1, remaining), matching: .images) {
                                ActionIcon("相册", systemImage: "photo.on.rectangle.angled")
                            }
                            .motionToolbarButton(index: 0)
                            .disabled(remaining == 0 || busy)

                            Button {
                                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                                    showCamera = true
                                } else {
                                    error = "这台设备没有可用相机。"
                                }
                            } label: {
                                ActionIcon("拍照", systemImage: "camera")
                            }
                            .motionToolbarButton(index: 1)
                            .disabled(remaining == 0 || busy)

                            Button {
                                showPhotos = true
                            } label: {
                                ActionIcon("照片墙", systemImage: "square.grid.2x2")
                            }
                            .motionToolbarButton(index: 2)
                            .disabled(remaining == 0 || busy)

                            Menu {
                                aiMenu
                            } label: {
                                ActionIcon("AI 写作助手", systemImage: "sparkles")
                                    .foregroundStyle(AISettingsStore.shared.isConfigured ? Color.adaptiveAccent(colorScheme) : .primary)
                            }
                            .motionToolbarButton(index: 3)
                            .disabled(busy)
                        }
                        .motionFloatingToolbar(fromBottom: false)
                        .buttonStyle(CollectionPressStyle())

                        Spacer(minLength: 0)
                    }

                    Divider()

                    VStack(alignment: .leading, spacing: 4) {
                        Text("发表状态")
                            .font(.subheadline.weight(.medium))
                            .accessibilityAddTraits(.isHeader)

                        ContentActionChoices {
                            stateButton("已发表", value: .published)
                            stateButton("未发表", value: .unpublished)
                        }
                    }

                    DatePicker("日期", selection: $date, displayedComponents: .date)
                        .font(.subheadline)

                    if let error {
                        Label(error, systemImage: "exclamationmark.circle")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }

                    Text(publishState == .published
                        ? "选择「已发表」将加入待推送队列，在首页点击「一键推送」即可同步至线上网站。"
                        : "选择「未发表」将作为草稿仅保留在本机，随时可修改或转为发表。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.top, 2)
                }
                .padding(20)
                .motionSheetContent(index: 0)
            }
            .appPageBackground()
            .motionBackdropRecede(showsCustomAI)
            .appNavigationTitle(post == nil ? "写说说" : "编辑说说")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        if dirty { discard = true } else { dismiss() }
                    } label: {
                        ToolbarActionIcon("取消", systemImage: "xmark")
                    }
                    .disabled(busy)
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        save()
                    } label: {
                        ToolbarActionIcon(
                            publishState == .published ? "发表" : "保存",
                            systemImage: publishState == .published ? "paperplane" : "checkmark"
                        )
                    }
                    .toolbarConfirmationStyle()
                    .disabled(!hasContent || content.count > 50_000 || busy)
                }
            }
            .interactiveDismissDisabled(dirty || busy)
            .alert("放弃未保存的修改？", isPresented: $discard) {
                Button("放弃修改", role: .destructive) { dismiss() }
                Button("继续编辑", role: .cancel) { }
            } message: {
                Text("当前编辑的内容与照片尚未保存，退出后将不会保留。")
            }
            .overlay {
                MotionCenteredPanelOverlay(
                    isPresented: $showsCustomAI,
                    title: "AI 自定义指令",
                    message: "输入你想让 AI 改写或润色的方向。"
                ) {
                    VStack(spacing: 12) {
                        TextField("例如：改成轻松幽默的一句话", text: $customAIInstruction)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .background(
                                Color.primary.opacity(colorScheme == .dark ? 0.09 : 0.055),
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                            )
                        HStack(spacing: 10) {
                            Button("取消") {
                                customAIInstruction = ""
                                showsCustomAI = false
                            }
                            .contentActionStyle(.standard, size: .medium)
                            .frame(maxWidth: .infinity)

                            Button("生成") {
                                let instruction = customAIInstruction.trimmingCharacters(in: .whitespacesAndNewlines)
                                customAIInstruction = ""
                                showsCustomAI = false
                                if !instruction.isEmpty {
                                    activeAIRequest = AIWritingRequest(
                                        title: "AI 说说助手",
                                        applyTitle: "替换说说",
                                        system: AIWritingPrompts.talkSystem,
                                        prompt: AIWritingPrompts.talkCustom(instruction: instruction, text: content)
                                    ) { result in content = result }
                                }
                            }
                            .contentActionStyle(.prominent, size: .medium)
                            .disabled(customAIInstruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            .frame(maxWidth: .infinity)
                        }
                    }
                }
            }
            .sheet(isPresented: $showsAISettings) {
                NavigationStack {
                    AISettingsScreen(isPresentedInSheet: true)
                }
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(28)
            }
            .sheet(item: $activeAIRequest) { request in
                AIResultSheet(request: request)
            }
            .sheet(isPresented: $showPhotos) {
                SitePhotoPicker(photos: library.photos(in: .published) + library.photos(in: .unpublished), limit: remaining) { selected in
                    for image in selected where !kept.contains(where: { $0.src == image.src }) {
                        kept.append(image)
                    }
                }
            }
            .fullScreenCover(isPresented: $showCamera) {
                CameraPicker { image in
                    guard remaining > 0, let data = image.jpegData(compressionQuality: 0.9),
                          let draft = TalkImageConverter.convert(data) else { return }
                    added.append(draft)
                }
                .ignoresSafeArea()
            }
            .onChange(of: pickerItems) { _, items in
                guard !items.isEmpty else { return }
                Task {
                    busy = true
                    defer { busy = false; pickerItems = [] }
                    for item in items {
                        guard remaining > 0 else { break }
                        do {
                            guard let data = try await item.loadTransferable(type: Data.self),
                                  let draft = TalkImageConverter.convert(data) else {
                                error = "有一张图片无法读取，请重新选择。"
                                continue
                            }
                            added.append(draft)
                        } catch {
                            self.error = error.localizedDescription
                        }
                    }
                }
            }
        }
    }

    // MARK: - Inline #Tag Ribbon & AI Menu

    private var tagRibbon: some View {
        VStack(alignment: .leading, spacing: 7) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(detectedTags, id: \.self) { tag in
                        Text("#\(tag)")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.adaptiveOnAccent(colorScheme))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(Color.adaptiveAccent(colorScheme), in: Capsule())
                            .transition(.motionChip(reduceMotion: reduceMotion))
                    }

                    TextField("#添加标签", text: $newTagText)
                        .font(.caption)
                        .textFieldStyle(.plain)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4.5)
                        .frame(width: 90)
                        .background(Color.primary.opacity(colorScheme == .dark ? 0.09 : 0.055), in: Capsule())
                        .onSubmit { appendTagFromField() }

                    if !newTagText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Button("加入") { appendTagFromField() }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.adaptiveAccent(colorScheme))
                    }

                    ForEach(suggestedTags.prefix(6), id: \.self) { suggestion in
                        Button("+ #\(suggestion)") {
                            insertHashtag(suggestion)
                        }
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.primary.opacity(colorScheme == .dark ? 0.09 : 0.055), in: Capsule())
                        .buttonStyle(.plain)
                    }
                }
                .animation(MotionTokens.shared.listAnimation(reduceMotion: reduceMotion), value: detectedTags)
            }
        }
    }

    private func appendTagFromField() {
        let parsed = BlogPost.parseTags(newTagText)
        for tag in parsed {
            insertHashtag(tag)
        }
        newTagText = ""
    }

    private func insertHashtag(_ tag: String) {
        let cleaned = tag.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard !cleaned.isEmpty else { return }
        Haptics.selection()
        let sep = content.isEmpty || content.hasSuffix(" ") || content.hasSuffix("\n") ? "" : " "
        content += "\(sep)#\(cleaned) "
    }

    @ViewBuilder
    private var aiMenu: some View {
        let configured = AISettingsStore.shared.isConfigured
        let hasText = !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        if !configured {
            Button {
                showsAISettings = true
            } label: {
                Label("配置 AI 写作助手…", systemImage: "gearshape")
            }
        } else {
            Section("AI 写作") {
                Button {
                    activeAIRequest = AIWritingRequest(
                        title: "润色说说",
                        applyTitle: "替换正文",
                        system: AIWritingPrompts.talkSystem,
                        prompt: AIWritingPrompts.talkPolish(content)
                    ) { result in content = result }
                } label: {
                    Label("润色说说", systemImage: "wand.and.stars")
                }
                .disabled(!hasText)

                Button {
                    activeAIRequest = AIWritingRequest(
                        title: "扩写细节",
                        applyTitle: "替换正文",
                        system: AIWritingPrompts.talkSystem,
                        prompt: AIWritingPrompts.talkExpand(content)
                    ) { result in content = result }
                } label: {
                    Label("扩写细节", systemImage: "text.append")
                }
                .disabled(!hasText)

                Button {
                    activeAIRequest = AIWritingRequest(
                        title: "推荐 #标签",
                        applyTitle: "追加标签",
                        system: AIWritingPrompts.talkSystem,
                        prompt: AIWritingPrompts.talkRecommendTags(text: content, existingTags: existingTags)
                    ) { result in
                        let tags = TalkPost.extractTags(from: result)
                        if !tags.isEmpty {
                            for t in tags where !detectedTags.contains(where: { $0.caseInsensitiveCompare(t) == .orderedSame }) {
                                insertHashtag(t)
                            }
                        } else {
                            let sep = content.isEmpty || content.hasSuffix("\n") ? "" : "\n"
                            content += sep + result
                        }
                    }
                } label: {
                    Label("智能推荐 #标签", systemImage: "number")
                }
                .disabled(!hasText)

                Button {
                    showsCustomAI = true
                } label: {
                    Label("自定义指令…", systemImage: "text.bubble")
                }
            }

            Section {
                Button {
                    showsAISettings = true
                } label: {
                    Label("AI 设置（\(AISettingsStore.shared.model)）", systemImage: "gearshape")
                }
            }
        }
    }

    private var imageGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
            ForEach(Array(kept.enumerated()), id: \.offset) { index, image in
                removable {
                    Group {
                        if let url = image.url, url.isFileURL {
                            LocalPhotoImage(url: url)
                        } else if let url = image.url, let local = localMediaResolver(url) ?? offlineWebsite?.imageURL(for: url) {
                            LocalPhotoImage(url: local)
                        } else if let url = image.url {
                            RemotePhotoImage(url: url, contentMode: .fill, allowsRetry: false, maximumPixelSize: 600)
                        } else {
                            Color.secondary.opacity(0.12)
                        }
                    }
                } remove: {
                    kept.remove(at: index)
                }
            }

            ForEach(added) { image in
                removable {
                    if let ui = UIImage(data: image.jpeg) {
                        Image(uiImage: ui).resizable().scaledToFill()
                    }
                } remove: {
                    added.removeAll { $0.id == image.id }
                }
            }
        }
    }

    private func removable<Content: View>(@ViewBuilder image: () -> Content, remove: @escaping () -> Void) -> some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay { image().allowsHitTesting(false) }
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(alignment: .topTrailing) {
                Button(action: remove) {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 24, height: 24)
                        .background(.black.opacity(0.58), in: Circle())
                        .overlay {
                            Circle().strokeBorder(.white.opacity(0.24), lineWidth: 0.7)
                        }
                        .padding(6)
                        .frame(minWidth: 38, minHeight: 38, alignment: .topTrailing)
                        .contentShape(Rectangle())
                }
                .buttonStyle(CollectionPressStyle())
                .accessibilityLabel("移除图片")
            }
    }

    private func stateButton(_ title: String, value: ContentStatusFilter) -> some View {
        let isSelected = publishState == value
        return Button {
            Haptics.selection()
            withAnimation(MotionTokens.shared.listAnimation(reduceMotion: reduceMotion)) {
                publishState = value
            }
        } label: {
            Label(title, systemImage: isSelected ? "checkmark" : "circle")
                .foregroundStyle(isSelected ? Color.adaptiveOnAccent(colorScheme) : .primary)
                .padding(.horizontal, 4)
        }
        .nativeFilterCapsuleStyle(isSelected: isSelected)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    private func save() {
        Haptics.medium()
        appendTagFromField()
        do {
            try library.saveTalk(
                text: content.trimmingCharacters(in: .whitespacesAndNewlines),
                date: date,
                kept: kept,
                newImages: added.map { ($0.jpeg, $0.width, $0.height) },
                editing: post,
                targetState: publishState
            )
            onSaved()
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
