import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

struct AIWritingRequest: Identifiable {
    let id = UUID()
    let title: String
    let applyTitle: String
    let system: String
    let prompt: String
    let onApply: (String) -> Void
}

/// Interactive streaming sheet modeled after longBlog's `LBAIResultViewController`:
/// streams AI output live, lets the user edit or regenerate before applying, and cancels on dismiss.
@MainActor
struct AIResultSheet: View {
    let request: AIWritingRequest

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var output = ""
    @State private var isStreaming = true
    @State private var errorMessage: String?
    @State private var copied = false
    @State private var streamTask: Task<Void, Never>?

    private var trimmedOutput: String {
        output.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var accent: Color { Color.adaptiveAccent(colorScheme) }

    private var statusStateKey: String {
        if isStreaming { return "streaming" }
        if errorMessage != nil { return "error" }
        if copied { return "copied" }
        return trimmedOutput.isEmpty ? "empty" : "done"
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                statusRow
                    .id(statusStateKey)
                    .transition(.motionInlineSwap(reduceMotion: reduceMotion))
                    .motionSheetContent(index: 0)

                Group {
                    if isStreaming {
                        ScrollViewReader { proxy in
                            ScrollView {
                                Text(output.isEmpty ? "正在等待模型响应…" : output)
                                    .font(.body)
                                    .foregroundStyle(output.isEmpty ? .secondary : .primary)
                                    .lineSpacing(5)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(14)
                                    .id("ai-stream-tail")
                            }
                            .onChange(of: output) { _, _ in
                                proxy.scrollTo("ai-stream-tail", anchor: .bottom)
                            }
                        }
                        .transition(.opacity)
                    } else {
                        TextEditor(text: $output)
                            .scrollContentBackground(.hidden)
                            .font(.body)
                            .lineSpacing(5)
                            .padding(10)
                            .transition(.opacity)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .collectionSurface(radius: 18)
                .motionSheetContent(index: 1)

                actionBar
                    .id(isStreaming ? "bar-streaming" : "bar-ready")
                    .transition(.motionInlineSwap(reduceMotion: reduceMotion))
                    .motionSheetContent(index: 2)
            }
            .animation(MotionTokens.shared.tabAnimation(reduceMotion: reduceMotion), value: statusStateKey)
            .animation(MotionTokens.shared.tabAnimation(reduceMotion: reduceMotion), value: isStreaming)
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 14)
            .appPageBackground()
            .appNavigationTitle(request.title)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        streamTask?.cancel()
                        dismiss()
                    } label: {
                        ToolbarActionIcon("关闭", systemImage: "xmark")
                    }
                }
            }
            .onAppear { startStream() }
            .onDisappear { streamTask?.cancel() }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(28)
    }

    private var statusRow: some View {
        HStack(spacing: 8) {
            if isStreaming {
                ProgressView().controlSize(.small)
                Text("正在生成 · \(AISettingsStore.shared.model)")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
            } else if let errorMessage {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
                Text(errorMessage)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.red)
                    .lineLimit(2)
            } else if copied {
                Image(systemName: "checkmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(accent)
                Text("已复制到剪贴板")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(accent)
            } else if !trimmedOutput.isEmpty {
                Image(systemName: "sparkles")
                    .font(.caption)
                    .foregroundStyle(accent)
                Text("已完成（\(trimmedOutput.count) 字），可直接修改后再应用")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
            } else {
                Text("模型没有返回内容，请重新生成")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.horizontal, 4)
    }

    private var actionBar: some View {
        HStack(spacing: 8) {
            if isStreaming {
                Button {
                    streamTask?.cancel()
                    isStreaming = false
                } label: {
                    Label("停止生成", systemImage: "stop.circle")
                        .frame(maxWidth: .infinity)
                }
                .contentActionStyle(.standard, size: .medium)
            } else {
                Button {
                    Haptics.light()
                    startStream()
                } label: {
                    Label("重新生成", systemImage: "arrow.clockwise")
                }
                .contentActionStyle(.standard, size: .medium)

                Button {
                    #if canImport(UIKit)
                    UIPasteboard.general.string = trimmedOutput
                    #endif
                    Haptics.selection()
                    copied = true
                } label: {
                    Label("复制", systemImage: "doc.on.doc")
                }
                .contentActionStyle(.standard, size: .medium)
                .disabled(trimmedOutput.isEmpty)

                Button {
                    guard !trimmedOutput.isEmpty else { return }
                    Haptics.medium()
                    let final = trimmedOutput
                    streamTask?.cancel()
                    dismiss()
                    request.onApply(final)
                } label: {
                    Label(request.applyTitle, systemImage: "checkmark")
                        .frame(maxWidth: .infinity)
                }
                .contentActionStyle(.prominent, size: .medium)
                .disabled(trimmedOutput.isEmpty)
            }
        }
    }

    private func startStream() {
        streamTask?.cancel()
        output = ""
        errorMessage = nil
        copied = false
        isStreaming = true
        streamTask = Task {
            do {
                let final = try await AIStreamingClient.stream(
                    system: request.system,
                    prompt: request.prompt,
                    onDelta: { delta in
                        output += delta
                    }
                )
                guard !Task.isCancelled else { return }
                if !final.isEmpty {
                    output = final
                }
                isStreaming = false
                Haptics.success()
            } catch is CancellationError {
                isStreaming = false
            } catch {
                guard !Task.isCancelled else { return }
                errorMessage = error.localizedDescription
                isStreaming = false
                Haptics.error()
            }
        }
    }
}
