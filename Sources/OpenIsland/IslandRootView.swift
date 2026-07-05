import SwiftUI
import IslandCore

/// Root SwiftUI view — matches DynamicNotchKit's `NotchView` layout exactly.
///
/// ## Critical pattern
///
/// DynamicNotchKit uses `.background {}` + `.mask {}` (NOT `.clipShape`):
/// - `.mask` clips both visuals AND hit-testing — clicks outside the pill
///   pass through to desktop/menu bar automatically. No custom hitTest needed.
/// - `.clipShape` only clips visuals, NOT hit-testing — it would block clicks.
///
/// ## Layout
///
/// ```
/// notchContent()
///     .background { Rectangle().foregroundStyle(.black).padding(-50) }  ← overshoot guard
///     .mask { NotchShape(...).padding(.horizontal, 0.5)
///                  .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top) }
/// ```
struct IslandRootView: View {
    @ObservedObject var model: IslandModel
    var onPillTapped: () -> Void
    var onPermissionReply: (String, String) -> Void
    var onHoverChanged: (Bool) -> Void

    // MARK: - Derived state (matches DynamicNotchKit's NotchView)

    private var isExpanded: Bool { model.visibility == .expanded }
    private var isCompact: Bool { model.visibility == .slim }
    private var isHidden: Bool { model.visibility == .hidden }

    private var notchHeight: CGFloat { max(model.notchSize.height, 1) }
    private var notchWidth: CGFloat { max(model.notchSize.width, 1) }
    private var menubarHeight: CGFloat { NSScreen.islandScreen?.menubarHeight ?? 32 }

    /// DynamicNotchKit: minWidth = notchSize.width + topCornerRadius * 2
    private var minWidth: CGFloat { notchWidth + topRadius * 2 }

    private var topRadius: CGFloat {
        isExpanded ? Theme.expandedTopRadius : Theme.compactTopRadius
    }
    private var bottomRadius: CGFloat {
        isExpanded ? Theme.expandedBottomRadius : Theme.compactBottomRadius
    }

    private var pillAccentColor: Color {
        Theme.toolColor(model.state.tool, state: model.state.state).swiftui
    }

    private var hasPendingPermission: Bool {
        model.state.pendingPermission != nil && model.config.showPermissionButtons
    }

    // MARK: - Body (DynamicNotchKit NotchView.body)

    var body: some View {
        notchContent()
            // Overshoot guard — DynamicNotchKit: "The opening/closing
            // animation can overshoot, so this makes sure that it's still black"
            .background {
                Rectangle()
                    .foregroundStyle(.black)
                    .padding(-50)
            }
            // .mask (NOT .clipShape!) — clips BOTH visuals AND hit-testing.
            // This is the key to click-through: clicks outside the mask
            // shape pass through to whatever is behind (menu bar, desktop).
            .mask {
                NotchShape(
                    topCornerRadius: topRadius,
                    bottomCornerRadius: bottomRadius
                )
                .padding(.horizontal, 0.5) // Anti-aliasing pad
                .frame(
                    width: !isHidden ? nil : minWidth,
                    height: !isHidden ? nil : notchHeight
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
            .animation(.smooth, value: isHidden)
            // THIS IS THE CRITICAL FIX — DynamicNotchKit's NotchContentView
            // wraps everything in this frame. Without it, SwiftUI doesn't
            // fill the NSHostingView and the content isn't anchored to the
            // top of the half-screen canvas (where the notch is).
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    // MARK: - Notch content (DynamicNotchKit NotchView.notchContent)

    private func notchContent() -> some View {
        ZStack {
            // Compact pill content
            compactContent()
                .fixedSize()
                .frame(
                    width: isCompact ? nil : notchWidth,
                    height: (isCompact && model.hovering) ? menubarHeight : notchHeight
                )

            // Expanded card content
            expandedContent()
                .fixedSize()
                .frame(
                    maxWidth: isExpanded ? nil : 0,
                    maxHeight: isExpanded ? nil : 0
                )
        }
        .padding(.horizontal, topRadius)
        .fixedSize()
        .frame(minWidth: minWidth, minHeight: notchHeight)
        .onHover { hovering in
            handleHover(hovering)
        }
    }

    // MARK: - Compact pill

    private func compactContent() -> some View {
        HStack(spacing: 0) {
            // Leading content (state dot)
            if isCompact {
                stateDot
                    .padding(.leading, 8)
                    .safeAreaInset(edge: .leading, spacing: 0) { Color.clear.frame(width: 8) }
                    .safeAreaInset(edge: .top, spacing: 0) { Color.clear.frame(height: 4) }
                    .safeAreaInset(edge: .bottom, spacing: 0) { Color.clear.frame(height: 8) }
                    .transition(.opacity)
            }

            // Spacer matching notch width (DynamicNotchKit pattern)
            Spacer()
                .frame(width: notchWidth)

            // Trailing content (elapsed)
            if isCompact {
                trailingContent
                    .padding(.trailing, 8)
                    .safeAreaInset(edge: .trailing, spacing: 0) { Color.clear.frame(width: 8) }
                    .safeAreaInset(edge: .top, spacing: 0) { Color.clear.frame(height: 4) }
                    .safeAreaInset(edge: .bottom, spacing: 0) { Color.clear.frame(height: 8) }
                    .transition(.opacity)
            }
        }
        .frame(height: notchHeight)
        .contentShape(Rectangle())
        .onTapGesture {
            onPillTapped()
            if Theme.hoverHapticFeedback {
                NSHapticFeedbackManager.defaultPerformer
                    .perform(.alignment, performanceTime: .default)
            }
        }
    }

    private var stateDot: some View {
        let color = pillAccentColor
        return ZStack {
            Circle()
                .fill(color.opacity(0.35))
                .frame(width: 12, height: 12)
                .opacity(model.state.isActive ? 1 : 0)
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
        }
    }

    @ViewBuilder
    private var trailingContent: some View {
        if model.state.isActive, model.state.startedAt > 0 {
            Text(Elapsed.format(model.state.startedAt))
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .foregroundColor(.white.opacity(0.55))
                .monospacedDigit()
                .lineLimit(1)
        }
    }

    // MARK: - Expanded card (DynamicNotchKit expandedContent pattern)

    private func expandedContent() -> some View {
        HStack(spacing: 0) {
            if isExpanded {
                VStack(spacing: 0) {
                    expandedHeader
                        .padding(.top, 8)
                        .padding(.bottom, 6)
                    expandedBody
                        .padding(.bottom, 10)
                }
                .padding(.horizontal, 12)
                .transition(
                    .opacity.combined(with: .scale(scale: 0.94, anchor: .top))
                )
            }
        }
        // DynamicNotchKit: safe area insets
        .safeAreaInset(edge: .top, spacing: 0) { Color.clear.frame(height: notchHeight) }
        .safeAreaInset(edge: .bottom, spacing: 0) { Color.clear.frame(height: 10) }
        .safeAreaInset(edge: .leading, spacing: 0) { Color.clear.frame(width: 10) }
        .safeAreaInset(edge: .trailing, spacing: 0) { Color.clear.frame(width: 10) }
        .frame(minWidth: notchWidth)
    }

    private var expandedHeader: some View {
        HStack(spacing: 8) {
            ZStack {
                Circle()
                    .fill(pillAccentColor.opacity(0.20))
                    .frame(width: 24, height: 24)
                Image(systemName: Theme.toolSymbol(model.state.tool))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(pillAccentColor)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(primaryLineTitle)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundColor(.white)
                    .lineLimit(1)
                if !model.state.label.isEmpty {
                    Text(model.state.label)
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundColor(.white.opacity(0.50))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            Spacer(minLength: 4)
            if model.state.isActive, model.state.startedAt > 0 {
                Text(Elapsed.format(model.state.startedAt))
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundColor(.white.opacity(0.50))
                    .monospacedDigit()
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
    }

    @ViewBuilder
    private var expandedBody: some View {
        if hasPendingPermission, let pending = model.state.pendingPermission {
            permissionButtons(pending: pending)
        } else {
            VStack(spacing: 6) {
                if let summary = model.state.todoSummary {
                    todoStrip(done: summary.done, total: summary.total)
                }
                if !model.state.history.isEmpty {
                    historyList
                }
            }
        }
    }

    private var primaryLineTitle: String {
        if !model.state.tool.isEmpty { return model.state.tool }
        return model.state.pillLabel
    }

    // MARK: Todo progress strip

    private func todoStrip(done: Int, total: Int) -> some View {
        let frac = total > 0 ? CGFloat(done) / CGFloat(total) : 0
        return VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text("Progress")
                    .font(.system(size: 8, weight: .semibold, design: .rounded))
                    .foregroundColor(.white.opacity(0.40))
                    .textCase(.uppercase)
                Spacer()
                Text("\(done)/\(total)")
                    .font(.system(size: 9, weight: .medium, design: .monospaced))
                    .foregroundColor(.white.opacity(0.60))
                    .monospacedDigit()
            }
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(.white.opacity(0.10))
                    .frame(height: 3)
                RoundedRectangle(cornerRadius: 2)
                    .fill(pillAccentColor)
                    .frame(width: max(3, 180 * frac), height: 3)
                    .animation(.spring(duration: 0.4, bounce: 0.10), value: frac)
            }
        }
    }

    // MARK: Permission buttons

    private func permissionButtons(pending: PendingPermission) -> some View {
        HStack(spacing: 4) {
            permissionButton(label: "Deny", tint: Theme.permissionDenyTint.swiftui, response: PermissionReply.responseDeny, id: pending.id)
            permissionButton(label: "Allow", tint: Theme.permissionAllowTint.swiftui, response: PermissionReply.responseAllow, id: pending.id)
            permissionButton(label: "Always", tint: Theme.permissionAlwaysTint.swiftui, response: PermissionReply.responseAlways, id: pending.id)
        }
    }

    private func permissionButton(label: String, tint: Color, response: String, id: String) -> some View {
        Button {
            onPermissionReply(id, response)
        } label: {
            Text(label)
                .font(.system(size: 10, weight: .semibold, design: .rounded))
                .foregroundColor(tint)
                .frame(maxWidth: .infinity)
                .frame(height: 26)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(tint.opacity(0.16))
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .strokeBorder(tint.opacity(0.45), lineWidth: 0.5)
                        )
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: History list

    private var historyList: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("Recent")
                .font(.system(size: 8, weight: .semibold, design: .rounded))
                .foregroundColor(.white.opacity(0.40))
                .textCase(.uppercase)
            VStack(spacing: 2) {
                ForEach(Array(model.state.history.prefix(3).enumerated()), id: \.offset) { _, entry in
                    historyRow(entry: entry)
                }
            }
        }
    }

    private func historyRow(entry: HistoryEntry) -> some View {
        HStack(spacing: 5) {
            Image(systemName: Theme.toolSymbol(entry.tool))
                .font(.system(size: 8, weight: .medium))
                .foregroundColor(.white.opacity(0.50))
                .frame(width: 10)
            Text(entry.tool)
                .font(.system(size: 9, weight: .medium, design: .rounded))
                .foregroundColor(.white.opacity(0.70))
                .lineLimit(1)
            if !entry.label.isEmpty {
                Text(entry.label)
                    .font(.system(size: 8, design: .monospaced))
                    .foregroundColor(.white.opacity(0.35))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 2)
            if entry.duration > 0 {
                Text(String(format: "%.1fs", entry.duration))
                    .font(.system(size: 8, weight: .medium, design: .monospaced))
                    .foregroundColor(.white.opacity(0.30))
                    .monospacedDigit()
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
    }

    // MARK: - Hover

    private func handleHover(_ hovering: Bool) {
        model.hovering = hovering
        if hovering && Theme.hoverHapticFeedback {
            NSHapticFeedbackManager.defaultPerformer
                .perform(.alignment, performanceTime: .default)
        }
        onHoverChanged(hovering)
    }
}

// MARK: - NSColor ↔ Color bridge

private extension NSColor {
    var swiftui: Color { Color(nsColor: self) }
}
