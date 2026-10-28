import SwiftUI
import IslandCore

/// Root SwiftUI view — mirrors DynamicNotchKit's `NotchView` layout exactly.
///
/// ## Architecture
///
/// DynamicNotchKit uses three layers:
/// 1. `NotchContentView` — shadow + `.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)`
/// 2. `NotchView` — notch shape mask + content + x-offset compensation
/// 3. `DynamicNotch` — state management + window lifecycle
///
/// Our `IslandRootView` combines NotchContentView + NotchView into one view.
///
/// ## Critical pattern
///
/// DynamicNotchKit uses `.background {}` + `.mask {}` (NOT `.clipShape`):
/// - `.mask` clips both visuals AND hit-testing — clicks outside the pill
///   pass through to desktop/menu bar automatically. No custom hitTest needed.
/// - `.clipShape` only clips visuals, NOT hit-testing — it would block clicks.
///
/// ## X-offset compensation
///
/// When compact leading/trailing content have different widths, the pill
/// shifts so it stays visually centered around the notch:
///   compactXOffset = (trailingWidth - leadingWidth) / 2
/// The mask shifts by this amount, and the content shifts opposite.
struct IslandRootView: View {
    @ObservedObject var model: IslandModel
    var onPillTapped: () -> Void
    var onPermissionReply: (String, String) -> Void
    var onHoverChanged: (Bool) -> Void

    // Width tracking stored in the model (avoids @State which needs
    // Xcode.app's SwiftUI macro plugin). Updated via GeometryReader.
    private var compactLeadingWidth: CGFloat { model.compactLeadingWidth }
    private var compactTrailingWidth: CGFloat { model.compactTrailingWidth }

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

    // MARK: - X-offset compensation (DynamicNotchKit exact pattern)

    /// When the pill is compact, shift the whole mask so the pill stays
    /// visually centered around the notch even when leading/trailing
    /// content widths differ.
    private var xOffset: CGFloat {
        if !isCompact { return 0 }
        return compactXOffset
    }

    private var compactXOffset: CGFloat {
        (compactTrailingWidth - compactLeadingWidth) / 2
    }

    private var safeAreaInset: CGFloat { 15 }

    // MARK: - Body (DynamicNotchKit NotchContentView + NotchView combined)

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
            // X-offset compensation — keeps the pill centered around the
            // physical notch when left/right content widths differ.
            .offset(x: xOffset)
            // Shadow (DynamicNotchKit NotchContentView pattern)
            .shadow(
                color: .black.opacity(shadowOpacity),
                radius: shadowRadius
            )
            // NotchContentView wraps everything in this frame
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .animation(.smooth, value: [compactLeadingWidth, compactTrailingWidth])
    }

    // MARK: - Shadow (matches DynamicNotchKit NotchContentView)

    private var shadowOpacity: CGFloat {
        if isExpanded {
            return model.hovering ? 0.8 : 0.5
        } else {
            return 0.0
        }
    }

    private var shadowRadius: CGFloat {
        if isHidden { return 0 }
        if model.hovering && isExpanded { return 20 }
        return isExpanded ? 10 : 0
    }

    // MARK: - Notch content (DynamicNotchKit NotchView.notchContent)

    private func notchContent() -> some View {
        ZStack {
            compactContent()
                .fixedSize()
                .offset(x: isCompact ? 0 : compactXOffset)
                .frame(
                    width: isCompact ? nil : notchWidth,
                    height: (isCompact && model.hovering) ? menubarHeight : notchHeight
                )

            expandedContent()
                .fixedSize()
                .frame(
                    maxWidth: isExpanded ? nil : 0,
                    maxHeight: isExpanded ? nil : 0
                )
                .offset(x: isCompact ? -compactXOffset : 0)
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
            if isCompact {
                stateDot
                    .padding(.leading, 8)
                    .safeAreaInset(edge: .leading, spacing: 0) { Color.clear.frame(width: 8) }
                    .safeAreaInset(edge: .top, spacing: 0) { Color.clear.frame(height: 4) }
                    .safeAreaInset(edge: .bottom, spacing: 0) { Color.clear.frame(height: 8) }
                    .background(GeometryReader { g in Color.clear.onAppear { model.compactLeadingWidth = g.size.width }.onChange(of: g.size.width) { _, new in model.compactLeadingWidth = new } })
                    .transition(
                        .scale(scale: 0.01, anchor: .trailing)
                            .combined(with: .opacity)
                    )
            }

            // Spacer matching notch width (DynamicNotchKit pattern)
            Spacer()
                .frame(width: notchWidth)

            if isCompact {
                trailingContent
                    .padding(.trailing, 8)
                    .safeAreaInset(edge: .trailing, spacing: 0) { Color.clear.frame(width: 8) }
                    .safeAreaInset(edge: .top, spacing: 0) { Color.clear.frame(height: 4) }
                    .safeAreaInset(edge: .bottom, spacing: 0) { Color.clear.frame(height: 8) }
                    .background(GeometryReader { g in Color.clear.onAppear { model.compactTrailingWidth = g.size.width }.onChange(of: g.size.width) { _, new in model.compactTrailingWidth = new } })
                    .transition(
                        .scale(scale: 0.01, anchor: .leading)
                            .combined(with: .opacity)
                    )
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
                    .scale(scale: 0.6, anchor: .top)
                        .combined(with: .opacity)
                )
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) { Color.clear.frame(height: notchHeight) }
        .safeAreaInset(edge: .bottom, spacing: 0) { Color.clear.frame(height: safeAreaInset) }
        .safeAreaInset(edge: .leading, spacing: 0) { Color.clear.frame(width: safeAreaInset) }
        .safeAreaInset(edge: .trailing, spacing: 0) { Color.clear.frame(width: safeAreaInset) }
        .frame(minWidth: notchWidth, maxWidth: CGFloat(model.config.expandedCardWidth))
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
        VStack(alignment: .leading, spacing: 6) {
            if !pending.details.isEmpty {
                Text("Review request details")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(.white)
                ScrollView {
                    Text(pending.details)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundColor(.white.opacity(0.85))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
                .frame(height: 110)
            }
            if pending.canApprove && !pending.details.isEmpty {
                HStack(spacing: 4) {
                    permissionButton(label: "Deny", tint: Theme.permissionDenyTint.swiftui, response: PermissionReply.responseDeny, id: pending.id)
                    permissionButton(label: "Allow once", tint: Theme.permissionAllowTint.swiftui, response: PermissionReply.responseAllow, id: pending.id)
                }
            } else {
                Text("Review and respond in OpenCode.")
                    .font(.system(size: 10))
                    .foregroundColor(.white.opacity(0.85))
            }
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
