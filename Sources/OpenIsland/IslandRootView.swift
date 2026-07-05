import SwiftUI
import IslandCore

/// Root SwiftUI view for the OpenIsland pill + expanded detail card.
///
/// ## Layout (DynamicNotchKit pattern)
///
/// ```
/// ZStack {                                  ← anchored to top of half-screen canvas
///     NotchShapeMask {                      ← animated pill silhouette
///         PillContainer {                   ← VStack, colored black
///             CompactPillRow()               ← always shown, in the notch
///             if isExpanded {
///                 ExpandedCard()             ← header + (todos | perms | history)
///             }
///         }
///     }
/// }
/// ```
///
/// Mask + click-through handled at the NSView layer. The view itself is
/// pure SwiftUI — no mouse handling, no gestures beyond `.onTapGesture`
/// on the compact row (which toggles visibility).
struct IslandRootView: View {
    @ObservedObject var model: IslandModel

    // MARK: - Derived state

    private var isExpanded: Bool { model.visibility == .expanded }
    private var isVisible:  Bool { model.visibility != .hidden }

    private var notchHeight: CGFloat { max(model.notchSize.height, 1) }
    private var notchWidth:  CGFloat { max(model.notchSize.width,  1) }

    /// Width of the pill silhouette. Slim = exact notch width; expanded =
    /// max(cardWidth, notchWidth) so the silhouette doesn't collapse.
    private var pillWidth: CGFloat {
        isExpanded
            ? max(CGFloat(model.config.expandedCardWidth), notchWidth)
            : notchWidth
    }

    /// Animated corner radii — both interpolated by `NotchShape`.
    private var topRadius: CGFloat {
        isExpanded ? Theme.expandedTopRadius : Theme.compactTopRadius
    }
    private var bottomRadius: CGFloat {
        isExpanded ? Theme.expandedBottomRadius : Theme.compactBottomRadius
    }

    private var pillAccentColor: Color {
        Theme.toolColor(model.state.tool, state: model.state.state).swiftui
    }

    /// True when the expanded card has a pending permission. Drives the
    /// permission-bubble layout (header + buttons only — no progress /
    /// history — to keep the card compact and on-task).
    private var hasPendingPermission: Bool {
        model.state.pendingPermission != nil && model.config.showPermissionButtons
    }

    // MARK: - Body

    var body: some View {
        ZStack(alignment: .top) {
            // The pill + (optional) expanded card — clipped to the
            // Dynamic-Island silhouette. When expanded, the expanded card
            // widens to its full width and the compact pill blends in.
            VStack(spacing: isExpanded ? 4 : 0) {
                if isExpanded {
                    // When expanded, the compact pill's state-dot is
                    // preserved but its label is rendered inside the
                    // expanded header instead.
                    expandedHeader
                        .padding(.top, 8)
                } else {
                    compactPill
                }
                if isExpanded {
                    expandedBody
                        .padding(.horizontal, Theme.expandedSafeAreaInset)
                        .padding(.bottom, 12)
                        .transition(
                            .opacity.combined(
                                with: .scale(scale: 0.94, anchor: .top)
                            )
                        )
                }
            }
            .frame(width: pillWidth)
            .background(
                RoundedRectangle(cornerRadius: max(topRadius, bottomRadius))
                    .fill(Color.black)
            )
            .clipShape(
                NotchShape(
                    topCornerRadius: topRadius,
                    bottomCornerRadius: bottomRadius
                )
            )
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .shadow(
            color: .black.opacity(isExpanded ? 0.55 : 0.0),
            radius: isExpanded ? 16 : 0,
            x: 0,
            y: isExpanded ? 12 : 0
        )
        .opacity(isVisible ? 1 : 0)
        .animation(Theme.stateSpring, value: isVisible)
        .animation(Theme.stateSpring, value: isExpanded)
        .animation(Theme.stateSpring, value: model.hovering)
        .onHover { hovering in
            handleHover(hovering)
        }
    }

    // MARK: - Compact pill (always visible when not idle)

    private var compactPill: some View {
        HStack(spacing: 0) {
            stateDot
                .padding(.leading, 12)
            Spacer(minLength: 6)
            centreContent
            Spacer(minLength: 6)
            trailingContent
                .padding(.trailing, 12)
        }
        .frame(width: notchWidth, height: notchHeight)
        .contentShape(Rectangle())
        .onTapGesture {
            NotificationCenter.default.post(name: .islandPillTapped, object: nil)
            if Theme.hoverHapticFeedback {
                NSHapticFeedbackManager.defaultPerformer
                    .perform(.alignment, performanceTime: .default)
            }
        }
        .help("Click or scroll to expand · ⌘⇧E to toggle")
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

    /// Centre content priority: show the tool/label first (so users can
    /// see what's happening), fall back to animated dots only when there's
    /// nothing meaningful to show (idle / startedAt=0).
    @ViewBuilder
    private var centreContent: some View {
        if !model.state.pillLabel.isEmpty {
            Text(model.state.pillLabel)
                .font(.system(size: 10.5, weight: .medium, design: .rounded))
                .foregroundColor(.white.opacity(0.88))
                .lineLimit(1)
                .truncationMode(.tail)
        } else if model.state.isActive {
            thinkingDots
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

    /// Animated three-dot thinking indicator (cascading opacity).
    private var thinkingDots: some View {
        TimelineView(.animation(minimumInterval: 0.12)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            HStack(spacing: 3) {
                ForEach(0..<3, id: \.self) { i in
                    let phase = (sin(t * 4 + Double(i) * 0.8) + 1) / 2
                    Circle()
                        .fill(pillAccentColor.opacity(0.3 + phase * 0.7))
                        .frame(width: 4, height: 4)
                }
            }
        }
    }

    // MARK: - Expanded card

    /// Header row shown at the top of the expanded card.
    /// Used both inside the expanded card and as a "minimal" header when
    /// the expanded card is just the permissions prompt.
    private var expandedHeader: some View {
        HStack(spacing: 10) {
            // Tool / state icon
            ZStack {
                Circle()
                    .fill(pillAccentColor.opacity(0.20))
                    .frame(width: 28, height: 28)
                Image(systemName: Theme.toolSymbol(model.state.tool))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(pillAccentColor)
            }
            // Text column
            VStack(alignment: .leading, spacing: 1) {
                Text(primaryLineTitle)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundColor(.white)
                    .lineLimit(1)
                if !model.state.label.isEmpty {
                    Text(model.state.label)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundColor(.white.opacity(0.55))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            Spacer(minLength: 6)
            if model.state.isActive, model.state.startedAt > 0 {
                Text(Elapsed.format(model.state.startedAt))
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundColor(.white.opacity(0.55))
                    .monospacedDigit()
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
        .padding(.horizontal, Theme.expandedSafeAreaInset)
    }

    /// Body of the expanded card — the action surface below the header.
    /// Renders permission buttons (when pending), or progress + history
    /// (otherwise). Split by `hasPendingPermission` so the user sees
    /// buttons immediately when a permission is requested.
    @ViewBuilder
    private var expandedBody: some View {
        if hasPendingPermission, let pending = model.state.pendingPermission {
            permissionButtons(pending: pending)
        } else {
            VStack(spacing: 10) {
                if let summary = model.state.todoSummary {
                    todoStrip(done: summary.done, total: summary.total)
                }
                if !model.state.history.isEmpty {
                    historyList
                }
            }
        }
    }

    // MARK: Header row

    /// Title for the header — tool name when present, state word otherwise.
    private var primaryLineTitle: String {
        if !model.state.tool.isEmpty { return model.state.tool }
        return model.state.pillLabel
    }

    // MARK: Todo progress strip

    private func todoStrip(done: Int, total: Int) -> some View {
        let frac = total > 0 ? CGFloat(done) / CGFloat(total) : 0
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Progress")
                    .font(.system(size: 9, weight: .semibold, design: .rounded))
                    .foregroundColor(.white.opacity(0.45))
                    .textCase(.uppercase)
                Spacer()
                Text("\(done) / \(total)")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundColor(.white.opacity(0.65))
                    .monospacedDigit()
            }
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 3)
                    .fill(.white.opacity(0.10))
                    .frame(height: 5)
                RoundedRectangle(cornerRadius: 3)
                    .fill(pillAccentColor)
                    .frame(width: max(4, (pillWidth - Theme.expandedSafeAreaInset * 2) * frac), height: 5)
                    .animation(Theme.stateSpring, value: frac)
            }
        }
    }

    // MARK: Permission buttons

    /// Compact three-button row for permission bubbles.
    ///
    /// Buttons sized to fit comfortably in the card width — measured for
    /// the largest expected card (`Theme.expandedCardWidth = 340`). Each
    /// button gets `~100pt` of width with `~6pt` spacing — enough for
    /// "Deny" / "Allow" / "Always" labels on a single line.
    ///
    /// Semantic colors are forced regardless of pill state, so the
    /// "Always" button is always purple (not orange) even when the pill
    /// is tinted orange because the agent is waiting.
    private func permissionButtons(pending: PendingPermission) -> some View {
        HStack(spacing: 6) {
            permissionButton(
                label: "Deny",
                tint: Theme.permissionDenyTint.swiftui,
                response: PermissionReply.responseDeny,
                id: pending.id
            )
            permissionButton(
                label: "Allow",
                tint: Theme.permissionAllowTint.swiftui,
                response: PermissionReply.responseAllow,
                id: pending.id
            )
            permissionButton(
                label: "Always",
                tint: Theme.permissionAlwaysTint.swiftui,
                response: PermissionReply.responseAlways,
                id: pending.id
            )
        }
    }

    private func permissionButton(
        label: String,
        tint: Color,
        response: String,
        id: String
    ) -> some View {
        Button {
            NotificationCenter.default.post(
                name: .islandPermissionReply,
                object: nil,
                userInfo: ["id": id, "response": response]
            )
        } label: {
            Text(label)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundColor(tint)
                .frame(maxWidth: .infinity)
                .frame(height: 30)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(tint.opacity(0.16))
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(tint.opacity(0.45), lineWidth: 0.5)
                        )
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(permissionShortcutHint(label: label))
    }

    /// Per-button keyboard hint for `.help(...)`.
    private func permissionShortcutHint(label: String) -> String {
        switch label {
        case "Deny":   return "Deny  (⌘⇧D)"
        case "Allow":  return "Allow  (⌘⇧A)"
        case "Always": return "Always allow  (click only)"
        default:       return label
        }
    }

    // MARK: History list (last 3 tool calls)

    private var historyList: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("Recent")
                .font(.system(size: 9, weight: .semibold, design: .rounded))
                .foregroundColor(.white.opacity(0.45))
                .textCase(.uppercase)

            VStack(spacing: 4) {
                ForEach(Array(model.state.history.prefix(3).enumerated()), id: \.offset) { _, entry in
                    historyRow(entry: entry)
                }
            }
        }
    }

    private func historyRow(entry: HistoryEntry) -> some View {
        HStack(spacing: 8) {
            Image(systemName: Theme.toolSymbol(entry.tool))
                .font(.system(size: 9, weight: .medium))
                .foregroundColor(.white.opacity(0.55))
                .frame(width: 12)
            Text(entry.tool)
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .foregroundColor(.white.opacity(0.75))
                .lineLimit(1)
            if !entry.label.isEmpty {
                Text(entry.label)
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundColor(.white.opacity(0.40))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 4)
            if entry.duration > 0 {
                Text(String(format: "%.1fs", entry.duration))
                    .font(.system(size: 9, weight: .medium, design: .monospaced))
                    .foregroundColor(.white.opacity(0.35))
                    .monospacedDigit()
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
    }

    // MARK: - Actions

    private func handleHover(_ hovering: Bool) {
        model.hovering = hovering
        if hovering && Theme.hoverHapticFeedback {
            NSHapticFeedbackManager.defaultPerformer
                .perform(.alignment, performanceTime: .default)
        }
        NotificationCenter.default.post(
            name: .islandHoverChanged,
            object: nil,
            userInfo: ["hovering": hovering]
        )
    }
}

// MARK: - Notification bridge

extension Notification.Name {
    static let islandPillTapped = Notification.Name("openisland.pill.tapped")
    static let islandPermissionReply = Notification.Name("openisland.permission.reply")
    static let islandHoverChanged = Notification.Name("openisland.hover.changed")
}

extension IslandModel {
    var isPinned: Bool { visibility == .expanded }
}

// MARK: - NSColor ↔ Color bridge for SwiftUI consumers.

private extension NSColor {
    var swiftui: Color { Color(nsColor: self) }
}
