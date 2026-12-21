import SwiftUI
import Observation

// MARK: - Rex-Inspired Global Toast & Overlay System

/// Semantic tones mirroring Rex 1.2's `ToastKind` (`neutral, success, information, warning, failure`).
enum ToastKind: Equatable, Sendable {
    case neutral
    case success
    case information
    case warning
    case failure

    var systemImage: String {
        switch self {
        case .neutral: return "sparkles"
        case .success: return "checkmark"
        case .information: return "info"
        case .warning: return "exclamationmark"
        case .failure: return "xmark"
        }
    }

    func iconColor(_ scheme: ColorScheme) -> Color {
        switch self {
        case .neutral:
            return Color.adaptiveAccent(scheme)
        case .success:
            return DashboardStyle.liveOnlineDot(scheme)
        case .information:
            return scheme == .dark
                ? Color(red: 0.45, green: 0.72, blue: 1.00)
                : Color(red: 0.14, green: 0.44, blue: 0.86)
        case .warning:
            return scheme == .dark
                ? Color(red: 0.98, green: 0.72, blue: 0.30)
                : Color(red: 0.76, green: 0.44, blue: 0.06)
        case .failure:
            return scheme == .dark ? .actionDestructiveOnDark : .actionDestructive
        }
    }
}

/// Visual layout density mirroring Rex 1.2's `ToastLayout` (`detailed, compact, contentSized`).
enum ToastLayout: Equatable, Sendable {
    case compact
    case detailed
    case contentSized
}

struct ToastAction {
    let title: String
    let handler: () -> Void

    init(title: String, handler: @escaping () -> Void) {
        self.title = title
        self.handler = handler
    }
}

struct ToastMessage: Identifiable {
    let id: UUID
    let kind: ToastKind
    let layout: ToastLayout
    let title: String
    let message: String?
    let action: ToastAction?
    let duration: TimeInterval

    init(
        id: UUID = UUID(),
        kind: ToastKind = .neutral,
        layout: ToastLayout? = nil,
        title: String,
        message: String? = nil,
        action: ToastAction? = nil,
        duration: TimeInterval = 3.8
    ) {
        self.id = id
        self.kind = kind
        if let layout {
            self.layout = layout
        } else if let message, !message.isEmpty {
            self.layout = .detailed
        } else {
            self.layout = action == nil ? .contentSized : .compact
        }
        self.title = title
        self.message = message
        self.action = action
        self.duration = duration
    }
}

/// Centralized global toast queue modeled on Rex 1.2's `ToastStore` + `OverlayCenter`.
@Observable @MainActor
final class ToastStore {
    private(set) var toasts: [ToastMessage] = []
    let maximumVisibleCount: Int = 2

    @ObservationIgnored private var dismissalTasks: [UUID: Task<Void, Never>] = [:]

    func show(
        title: String,
        message: String? = nil,
        kind: ToastKind = .neutral,
        layout: ToastLayout? = nil,
        duration: TimeInterval = 3.8,
        action: ToastAction? = nil
    ) {
        let toast = ToastMessage(
            kind: kind,
            layout: layout,
            title: title,
            message: message,
            action: action,
            duration: duration
        )
        enqueue(toast)
    }

    func enqueue(_ toast: ToastMessage) {
        if toasts.count >= maximumVisibleCount, let oldest = toasts.first {
            dismiss(id: oldest.id)
        }
        toasts.append(toast)
        scheduleAutoDismiss(for: toast)
    }

    func dismiss(id: UUID) {
        dismissalTasks[id]?.cancel()
        dismissalTasks.removeValue(forKey: id)
        toasts.removeAll { $0.id == id }
    }

    func dismissAll() {
        for task in dismissalTasks.values {
            task.cancel()
        }
        dismissalTasks.removeAll()
        toasts.removeAll()
    }

    private func scheduleAutoDismiss(for toast: ToastMessage) {
        guard toast.duration > 0 else { return }
        dismissalTasks[toast.id]?.cancel()
        let nanos = UInt64(max(0.5, toast.duration) * 1_000_000_000)
        dismissalTasks[toast.id] = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: nanos)
            guard !Task.isCancelled else { return }
            self?.dismiss(id: toast.id)
        }
    }
}

extension EnvironmentValues {
    @Entry var toastStore: ToastStore? = nil
}

// MARK: - Root Overlay Host (Pass-Through Glass Toast Stack)

@MainActor
struct OverlayHostView: View {
    let store: ToastStore

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 8) {
            ForEach(store.toasts) { toast in
                OverlayToastCard(
                    toast: toast,
                    onDismiss: {
                        withAnimation(MotionTokens.shared.exitAnimation(for: .toast, reduceMotion: reduceMotion)) {
                            store.dismiss(id: toast.id)
                        }
                    }
                )
                .transition(.motionToast(edge: .top, reduceMotion: reduceMotion))
            }
        }
        .padding(.horizontal, AppPageLayout.horizontalInset)
        .padding(.top, 8)
        .frame(maxWidth: QiyeSize.maxContentWidth)
        .animation(MotionTokens.shared.toastSpring(reduceMotion: reduceMotion), value: store.toasts.map(\.id))
        .zIndex(800)
    }
}

@MainActor
private struct OverlayToastCard: View {
    let toast: ToastMessage
    let onDismiss: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dragOffsetY: CGFloat = 0

    private let dismissalDistance: CGFloat = 28

    var body: some View {
        let isCapsule = toast.layout == .contentSized
        let cornerRadius: CGFloat = isCapsule ? 24 : 20

        HStack(spacing: 11) {
            kindBadge

            VStack(alignment: .leading, spacing: 2) {
                Text(toast.title)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(toast.layout == .detailed ? 2 : 1)
                    .fixedSize(horizontal: false, vertical: true)

                if let message = toast.message, !message.isEmpty {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: isCapsule ? nil : .infinity, alignment: .leading)

            if let action = toast.action {
                Button {
                    Haptics.light()
                    let handler = action.handler
                    onDismiss()
                    handler()
                } label: {
                    Text(action.title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.adaptiveOnAccent(colorScheme))
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(Color.adaptiveAccent(colorScheme), in: Capsule())
                }
                .buttonStyle(PressPlateStyle(pressedScale: 0.96, compressesShadow: false))
                .fixedSize()
            }
        }
        .padding(.horizontal, isCapsule ? 14 : 14)
        .padding(.vertical, isCapsule ? 10 : 12)
        .frame(maxWidth: isCapsule ? nil : .infinity, alignment: .leading)
        .materialBackdrop(
            level: .glass,
            radius: cornerRadius,
            showsBorder: true,
            showsSpecularRim: true,
            interactive: true,
            floatsOverContent: true
        )
        .offset(y: dragOffsetY)
        .opacity(dragDismissOpacity)
        .gesture(dismissDragGesture)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("global-overlay-toast")
        .accessibilityAction(named: Text("关闭提示")) {
            onDismiss()
        }
    }

    private var kindBadge: some View {
        let tint = toast.kind.iconColor(colorScheme)
        return ZStack {
            Circle()
                .fill(tint.opacity(colorScheme == .dark ? 0.22 : 0.13))
                .frame(width: 26, height: 26)
            Image(systemName: toast.kind.systemImage)
                .font(.system(size: 11.5, weight: .bold))
                .foregroundStyle(tint)
        }
        .accessibilityHidden(true)
    }

    private var dragDismissOpacity: Double {
        guard dragOffsetY < 0 else { return 1.0 }
        let progress = min(1.0, abs(dragOffsetY) / (dismissalDistance * 2.4))
        return max(0.35, 1.0 - progress * 0.65)
    }

    private var dismissDragGesture: some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .local)
            .onChanged { value in
                let dy = value.translation.height
                dragOffsetY = dy < 0 ? dy : dy * 0.22
            }
            .onEnded { value in
                let projected = value.predictedEndTranslation.height
                if value.translation.height < -dismissalDistance || projected < -(dismissalDistance * 1.6) {
                    Haptics.light()
                    onDismiss()
                } else {
                    withAnimation(MotionTokens.shared.toastSpring(reduceMotion: reduceMotion)) {
                        dragOffsetY = 0
                    }
                }
            }
    }
}
