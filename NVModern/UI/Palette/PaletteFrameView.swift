import AppKit
import SwiftUI

/// The one palette surface. Renders whichever frame is on top of the stack.
///
/// The header is the sentence so far, and no more of it than there is: root is
/// bare input; a verbs frame shows one accent noun pill; an object frame shows
/// that pill, the verb as plain text, and the picker's own placeholder.
@MainActor
struct PaletteFrameView: View {
    @ObservedObject var session: PaletteSession
    @ObservedObject var stack: PaletteStack

    /// Nothing is drawn before the first resolve lands (or the cap below
    /// expires), so the palette appears once, already at the height its rows
    /// need.
    @State private var isRevealed = false
    @State private var revealCapTask: Task<Void, Never>?
    /// The last size drawn with real rows. A pushed frame starts with none, so
    /// the surface holds this until its first resolve lands and then animates
    /// once, straight to the new size.
    @State private var settledSize: CGSize?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(session: PaletteSession) {
        self.session = session
        self.stack = session.stack
    }

    private var frame: PaletteFrameSpec {
        stack.top.spec
    }

    private var queryBinding: Binding<String> {
        Binding(
            get: { session.stack.query },
            set: { session.setQuery($0) }
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            sentenceRow
                .frame(height: PaletteFrameView.headerHeight)

            results
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            divider

            footer
        }
        // Only the surface moves. Rows and the selection land instantly, so
        // typing and arrowing never wait on a spring.
        .transaction { $0.animation = nil }
        .modifier(PaletteSurfaceSize(width: surfaceSize.width, height: surfaceSize.height))
        .modifier(PaletteSurface())
        .animation(reduceMotion ? nil : DesignTokens.Motion.paletteResize, value: surfaceSize)
        .scaleEffect(isRevealed ? 1 : 0.97, anchor: .top)
        .opacity(isRevealed ? 1 : 0)
        .onChange(of: surfaceSize, initial: true) { _, size in
            settledSize = size
        }
        .onAppear {
            // The first resolve is kicked before the host presents this view,
            // but it lands a beat later: revealing now would show the empty
            // frame at its minimum height and jump when the rows arrive.
            if session.resolveGeneration > 0 {
                reveal()
            } else {
                revealCapTask = Task { @MainActor in
                    try? await Task.sleep(nanoseconds: Self.revealCapNanoseconds)
                    guard !Task.isCancelled else { return }
                    reveal()
                }
            }
        }
        .onChange(of: session.resolveGeneration) { _, _ in
            reveal()
        }
        .onDisappear {
            revealCapTask?.cancel()
            revealCapTask = nil
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(frame.title)
    }

    /// Shows the surface, once, at whatever height the current sections ask
    /// for. Called by the first resolve, or by the cap if that resolve is slow.
    private func reveal() {
        guard !isRevealed else { return }
        revealCapTask?.cancel()
        revealCapTask = nil
        withAnimation(reduceMotion ? nil : DesignTokens.Motion.paletteReveal) {
            isRevealed = true
        }
    }

    // MARK: The sentence

    private var sentenceRow: some View {
        HStack(spacing: DesignTokens.Spacing.space3) {
            if nounLabel != nil || verbLabel != nil {
                sentenceChip
            } else {
                Image(systemName: frame.iconSystemName)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(PaletteInk.muted)
                    .accessibilityHidden(true)
            }

            OmniboxTextField(
                text: queryBinding,
                placeholder: placeholder,
                onSubmit: { session.activateSelection(openInNewTab: false) },
                onCommandSubmit: { session.activateSelection(openInNewTab: true) },
                onShiftSubmit: { session.activateSelectionInSideStack() },
                onEscape: { session.handleEscape() },
                onMoveUp: { session.moveSelection(by: -1) },
                onMoveDown: { session.moveSelection(by: 1) },
                onStepInto: { session.stepIntoSelection() },
                onBackspaceWhenEmpty: { session.pop() },
                onSpace: { session.toggleMarkOnSelection() },
                onToggleMode: { session.toggleMode($0) },
                onPresetShortcut: { session.applyPresetShortcut($0) }
            )
            // A focused NSTextField keeps its field editor across an immediate
            // palette replacement. Give each frame its own native field so the
            // placeholder and command callbacks cannot leak from the old frame.
            .id(frame.id)
            .frame(height: 24)
            .frame(minWidth: 140)

            if stack.query.isEmpty {
                Text(session.preset.shortcutLabel)
                    .font(DesignTokens.Typography.captionMono)
                    .foregroundStyle(PaletteInk.muted)
            } else {
                Button { session.setQuery("") } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(PaletteInk.muted)
                }
                .buttonStyle(.plain)
                .focusable(false)
                .accessibilityLabel("Clear search")
            }
        }
        // The chip sits tight in the field's corner; bare text starts on the
        // same left edge as the row titles below.
        .padding(.leading, nounLabel != nil || verbLabel != nil ? 7 : Self.rowPadding)
        .padding(.trailing, Self.rowPadding)
        .frame(height: Self.fieldHeight)
        .background(
            RoundedRectangle(cornerRadius: DesignTokens.Radius.palette - Self.inset, style: .continuous)
                .fill(Color.primary.opacity(0.05))
        )
        .padding(.horizontal, Self.inset)
        .padding(.top, Self.inset)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    /// The one noun the header names: the deepest bound subject on the stack,
    /// or the subject an object frame was pushed with. Root has none — the
    /// first row is the current document, so naming it twice said nothing.
    private var nounLabel: String? {
        if let bound = stack.frames.compactMap({ $0.spec.boundTarget }).last {
            return bound.breadcrumbLabel
        }
        if let subject = frame.subjectTarget {
            return subject.breadcrumbLabel
        }
        // An object frame reached from a preset (`⌘R`) still has a subject:
        // the tab's document. The sentence reads wrong without it.
        return frame.isArgumentFrame ? session.currentDocumentTitle : nil
    }

    /// The committed verb, shown only once its object frame is open.
    private var verbLabel: String? {
        guard frame.isArgumentFrame else { return nil }
        return frame.title
            .replacingOccurrences(of: "\u{2026}", with: "")
            .trimmingCharacters(in: .whitespaces)
    }

    private var placeholder: String {
        if session.isMultiSelectModeActive, !session.marked.isEmpty {
            return "\(session.marked.count) marked \u{00B7} Tab to bind"
        }
        return frame.placeholder
    }

    /// The sentence so far, `Budget.md › Rename`, as one pale chip. A long name
    /// gives way in the middle; the verb and the input never do.
    private var sentenceChip: some View {
        HStack(spacing: 5) {
            if let nounLabel {
                Text(nounLabel)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            if nounLabel != nil, verbLabel != nil {
                Image(systemName: "chevron.right")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(PaletteInk.muted)
                    .accessibilityHidden(true)
            }
            if let verbLabel {
                Text(verbLabel)
                    .lineLimit(1)
                    .fixedSize()
            }
        }
        .font(DesignTokens.Typography.secondary.weight(.semibold))
        .foregroundStyle(Color.primary)
        .padding(.horizontal, 8)
        .frame(height: 24)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(DesignTokens.Surface.activeSelection.opacity(0.24))
        )
        .layoutPriority(1)
    }

    // MARK: Results

    @ViewBuilder
    private var results: some View {
        let sections = stack.top.sections
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 0) {
                    if session.isAwaitingFrameResults {
                        EmptyView()
                    } else if sections.isEmpty {
                        PaletteEmptyStateRow(message: session.emptyMessage)
                    } else {
                        ForEach(sections) { section in
                            if !section.title.isEmpty {
                                PaletteSectionHeader(title: section.title)
                            }
                            ForEach(section.items) { item in
                                PaletteItemRow(
                                    item: item,
                                    sectionTitle: section.title,
                                    query: stack.top.query,
                                    isSelected: item.id == stack.top.selectedItemID,
                                    markState: markState(for: item),
                                    showsNounChevron: frame.isRoot,
                                    showsActionIcon: frame.sources == [.actions(category: PaletteFrameSpec.captureCategory)],
                                    onHoverSelect: { session.selectFromHover(itemID: item.id) },
                                    onSelect: { session.select(itemID: item.id) },
                                    onActivate: { session.activate(item, openInNewTab: false) }
                                )
                                .id(item.id)
                            }
                        }
                    }
                }
                .padding(.top, PaletteFrameView.rowsTopPadding)
                .padding(.bottom, PaletteFrameView.rowsBottomPadding)
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .onChange(of: stack.top.selectedItemID) { _, selectedID in
                guard let selectedID else { return }
                proxy.scrollTo(selectedID)
            }
        }
        .clipped()
    }

    /// Nil outside multi-select, or on a row that cannot be marked.
    private func markState(for item: PaletteItem) -> Bool? {
        guard session.isMultiSelectModeActive,
              item.target?.noteRelativePath != nil else {
            return nil
        }
        return session.marked[item.id] != nil
    }

    // MARK: Footer

    /// Active modes on the left; on the right what Enter does, and beside it the
    /// one other key worth knowing for this row.
    private var footer: some View {
        let selected = stack.top.selectedItem
        return HStack(spacing: DesignTokens.Spacing.space4) {
            modeIndicator
            Spacer()
            if isSteppableNounSelected(selected) {
                commandHint("⇥", "Actions")
            } else if stack.canPop {
                commandHint("⌫", "Back")
            }
            commandHint("⏎", primaryHintLabel(for: selected))
        }
        .padding(.horizontal, Self.inset + Self.rowPadding)
        .frame(height: Self.footerHeight)
    }

    @ViewBuilder
    private var modeIndicator: some View {
        let active = PaletteMode.allCases.filter { session.modes.contains($0) }
        if !active.isEmpty {
            HStack(spacing: DesignTokens.Spacing.space2) {
                Circle()
                    .fill(DesignTokens.Accent.intent)
                    .frame(width: 6, height: 6)
                Text(active.map(\.label).joined(separator: " \u{00B7} "))
                    .font(DesignTokens.Typography.caption)
                    .foregroundStyle(PaletteInk.secondary)
            }
        }
    }

    /// A noun Tab can bind as the subject. Only root offers this: an object
    /// frame is already collecting something, and its rows are objects even
    /// when they happen to denote a noun.
    private func isSteppableNounSelected(_ item: PaletteItem?) -> Bool {
        frame.isRoot && item?.target?.nounKind != nil
    }

    /// What Enter does: open, run, or collect the verb's object.
    private func primaryHintLabel(for item: PaletteItem?) -> String {
        if session.isMultiSelectModeActive, !session.marked.isEmpty {
            return "Actions for \(session.marked.count)"
        }
        guard let item else { return frame.primaryActionLabel.capitalized }
        switch item.activation {
        case .push, .pluginPick:
            return "Choose"
        case .runAction:
            return "Run"
        case .jumpToOutlineItem:
            return "Jump"
        case .openNote, .openFolder, .focusTab:
            return "Open"
        }
    }

    private var divider: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.08))
            .frame(height: 1)
    }

    private var surfaceSize: CGSize {
        let desired = CGSize(width: desiredWidth, height: desiredHeight)
        return session.isAwaitingFrameResults ? settledSize ?? desired : desired
    }

    /// Lists of verbs and short answers are narrow; anything that shows file
    /// names, folders, or snippets gets the full width.
    private var desiredWidth: CGFloat {
        if frame.isRoot {
            return PaletteQueryScope.parse(stack.top.query).scope == .actions ? Self.compactWidth : Self.wideWidth
        }
        switch frame.sources.first {
        case .actions, .textInput, .documentWidths, .editorThemes:
            return Self.compactWidth
        default:
            return Self.wideWidth
        }
    }

    /// Header, footer, and the rows the frame holds, capped at the host's
    /// preferred height. A menu should be as tall as its items, not a fixed
    /// box with dead space under a short list.
    private var desiredHeight: CGFloat {
        let sections = stack.top.sections
        var rows: CGFloat = 0
        for section in sections {
            if !section.title.isEmpty { rows += Self.sectionHeaderHeight }
            for item in section.items {
                rows += item.snippet?.isEmpty == false ? Self.snippetRowHeight : Self.rowHeight
            }
        }
        if sections.isEmpty { rows = Self.emptyStateHeight }
        let content = Self.headerHeight + 1 + Self.rowsTopPadding + Self.rowsBottomPadding + rows + Self.footerHeight
        return min(max(content, Self.minimumHeight), Self.maximumHeight)
    }

    static let compactWidth: CGFloat = 480
    static let wideWidth = WorkspaceCommandOverlayLayout.preferredWidth
    static let rowHeight: CGFloat = 30
    static let snippetRowHeight: CGFloat = 42
    /// Gap between the surface edge and the field or a row, and from there to
    /// their text. Field, rows, headers, and footer all share both.
    static let inset: CGFloat = 8
    static let rowPadding: CGFloat = 12
    static let fieldHeight: CGFloat = 38
    static let headerHeight: CGFloat = inset + fieldHeight
    static let footerHeight: CGFloat = 40
    static let sectionHeaderHeight: CGFloat = 28
    static let rowsTopPadding: CGFloat = 8
    static let rowsBottomPadding: CGFloat = 6
    static let emptyStateHeight: CGFloat = 44
    static let minimumHeight: CGFloat = headerHeight + footerHeight + 1 + emptyStateHeight
    static let maximumHeight: CGFloat = 480
    /// How long the reveal waits on the first resolve before showing the
    /// palette anyway. Long enough for the providers in practice, short enough
    /// that a slow one cannot make `⌘K` feel unresponsive.
    static let revealCapNanoseconds: UInt64 = 120_000_000

    private func commandHint(_ key: String, _ label: String) -> some View {
        HStack(spacing: DesignTokens.Spacing.space2) {
            Text(label)
                .font(DesignTokens.Typography.caption)
                .foregroundStyle(PaletteInk.muted)
            Text(key)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(PaletteInk.secondary)
                .frame(minWidth: 20, minHeight: 18)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(Color.primary.opacity(0.08))
                )
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Row

/// One palette row: title, optional snippet, then the verb's current value or
/// the row's meta, shortcut glyphs, and a chevron when the row pushes a frame.
/// Nouns get no chevron — the footer explains Tab. Nouns and the Capture
/// menu show icons; other verbs stay text-only.
struct PaletteItemRow: View {
    let item: PaletteItem
    /// Title of the section the row sits in. A subtitle that merely repeats
    /// it (an action's category under its own category header) is dropped.
    var sectionTitle: String = ""
    let query: String
    let isSelected: Bool
    /// Nil outside multi-select; true when this row is marked.
    var markState: Bool?
    /// Root nouns step into their verbs on Tab and say so with a caret; a
    /// folder in a picker is an answer, not a subject, and gets none.
    var showsNounChevron: Bool = false
    var showsActionIcon: Bool = false
    var onHoverSelect: () -> Void = {}
    var onSelect: () -> Void = {}
    var onActivate: () -> Void = {}

    private var hasSnippet: Bool {
        item.snippet?.isEmpty == false
    }

    private var isOutlineItem: Bool {
        if case .jumpToOutlineItem = item.activation { return true }
        return false
    }

    var body: some View {
        HStack(alignment: .center, spacing: DesignTokens.Spacing.space3) {
            if item.target != nil || showsActionIcon, let icon = item.iconSystemName {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .regular))
                    .foregroundStyle(isSelected ? Color.white.opacity(0.75) : PaletteInk.muted)
                    .frame(width: 14, height: 14)
            }

            if let markState {
                Text(markState ? "\u{25CF}" : "\u{25CB}")
                    .font(DesignTokens.Typography.captionMono)
                    .foregroundStyle(isSelected ? Color.white.opacity(0.9) : DesignTokens.Accent.intent)
                    .frame(width: 10)
            }

            VStack(alignment: .leading, spacing: DesignTokens.Spacing.space1) {
                Text(titleText)
                    .font(DesignTokens.Typography.body)
                    .foregroundStyle(primaryTextColor)
                    .lineLimit(1)

                if let snippet = item.snippet, !snippet.isEmpty {
                    Text(PaletteMatchHighlighter.highlight(snippet, terms: [PaletteQueryScope.parse(query).text], size: 12, color: primaryTextColor))
                        .font(DesignTokens.Typography.secondary)
                        .foregroundStyle(secondaryTextColor)
                        .lineLimit(1)
                }
            }
            .padding(.leading, CGFloat(min(item.indentation, 12)) * 12)

            Spacer(minLength: DesignTokens.Spacing.space3)

            if let value = item.value, !value.isEmpty {
                Text(value)
                    .font(DesignTokens.Typography.secondary)
                    .foregroundStyle(secondaryTextColor)
                    .lineLimit(1)
            } else if let subtitle = item.subtitle,
                      !subtitle.isEmpty,
                      subtitle.caseInsensitiveCompare(sectionTitle) != .orderedSame {
                Text(subtitle)
                    .font(isOutlineItem ? DesignTokens.Typography.secondary.monospaced() : DesignTokens.Typography.secondary)
                    .foregroundStyle(secondaryTextColor)
                    .multilineTextAlignment(.trailing)
                    .lineLimit(1)
            }

            if let shortcutLabel = item.shortcutLabel, !shortcutLabel.isEmpty {
                Text(shortcutLabel)
                    .font(DesignTokens.Typography.captionMono)
                    .foregroundStyle(secondaryTextColor)
            }

            // Verbs with an object push a frame; nouns step into their verbs
            // on Tab. Both are "there is more here", so both get the caret.
            if item.hasSubmenu || (showsNounChevron && item.target?.nounKind != nil) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(item.hasSubmenu ? secondaryTextColor : tertiaryTextColor)
            }
        }
        .padding(.horizontal, PaletteFrameView.rowPadding)
        .padding(.vertical, hasSnippet ? 5 : 2)
        .frame(height: hasSnippet ? PaletteFrameView.snippetRowHeight : PaletteFrameView.rowHeight)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isSelected ? DesignTokens.Surface.activeSelection : Color.clear)
        )
        .padding(.horizontal, PaletteFrameView.inset)
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            if case .active = phase {
                onHoverSelect()
            }
        }
        .onTapGesture {
            onSelect()
            onActivate()
        }
    }

    // Selected rows force white text. This is deliberate and load-bearing: the
    // selection fill is the system accent, where semantic primary text has no
    // guaranteed contrast.
    private var primaryTextColor: Color {
        isSelected ? .white : DesignTokens.TextStyle.primary
    }

    private var secondaryTextColor: Color {
        isSelected ? .white.opacity(0.82) : PaletteInk.secondary
    }

    private var tertiaryTextColor: Color {
        isSelected ? .white.opacity(0.7) : PaletteInk.muted
    }

    /// Every word of the query, wherever it appears in the title. The row that
    /// echoes typed text back is not a match for it and stays plain.
    private var titleText: AttributedString {
        guard item.echoesQuery == false else { return AttributedString(item.title) }
        return PaletteMatchHighlighter.highlight(
            item.title,
            terms: PaletteQueryScope.parse(query).text.split(whereSeparator: \.isWhitespace).map(String.init),
            size: 13,
            color: isSelected ? .white : .accentColor
        )
    }
}

enum PaletteMatchHighlighter {
    /// Marks every case-insensitive occurrence of each term. Fuzzy matches have
    /// no contiguous run to mark, so they stay plain.
    static func highlight(_ text: String, terms: [String], size: CGFloat, color: Color) -> AttributedString {
        var attr = AttributedString(text)
        for range in ranges(in: text, terms: terms) {
            guard let lower = AttributedString.Index(range.lowerBound, within: attr),
                  let upper = AttributedString.Index(range.upperBound, within: attr) else { continue }
            attr[lower..<upper].font = .system(size: size, weight: .semibold)
            attr[lower..<upper].foregroundColor = color
        }
        return attr
    }

    static func ranges(in text: String, terms: [String]) -> [Range<String.Index>] {
        terms.filter { !$0.isEmpty }.flatMap { term in
            var found: [Range<String.Index>] = []
            var cursor = text.startIndex
            while let range = text.range(of: term, options: .caseInsensitive, range: cursor..<text.endIndex) {
                found.append(range)
                cursor = range.upperBound
            }
            return found
        }
    }
}

// MARK: - Shared chrome pieces

/// Section header: one uppercase label, whether it names a category or the
/// subject a group of verbs acts on.
struct PaletteSectionHeader: View {
    let title: String

    var body: some View {
        Text(title)
            .font(DesignTokens.Typography.caption.weight(.medium))
            .foregroundStyle(PaletteInk.muted)
            .kerning(0.2)
            .lineLimit(1)
            // Row inset plus the row's own leading padding, so the header
            // sits on the same left edge as the titles under it.
            .padding(.horizontal, PaletteFrameView.inset + PaletteFrameView.rowPadding)
            .padding(.top, DesignTokens.Spacing.space3)
            .padding(.bottom, DesignTokens.Spacing.space2)
    }
}

/// Muted row shown when a frame has nothing to offer. Kept visually lighter
/// than a real result so it does not read as clickable.
struct PaletteEmptyStateRow: View {
    let message: String

    var body: some View {
        Text(message)
            .font(DesignTokens.Typography.secondary)
            .foregroundStyle(PaletteInk.muted)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, PaletteFrameView.inset + PaletteFrameView.rowPadding)
            .padding(.vertical, DesignTokens.Spacing.space3)
    }
}

/// Quiet text on glass. The shared grey tokens assume an opaque page; dark glass
/// is a mid grey that swallows them, so these are translucent label colours.
private enum PaletteInk {
    static let secondary = Color.primary.opacity(0.7)
    static let muted = Color(nsColor: .secondaryLabelColor)
}

/// The palette's size, as an upper bound the host can still shrink.
///
/// Explicitly animatable because a plain `.frame(maxWidth:maxHeight:)` is not:
/// its layout jumps to the final size. Interpolating here lays the content out
/// again on every frame, so the footer and glass edge travel together.
private struct PaletteSurfaceSize: ViewModifier, Animatable {
    var width: CGFloat
    var height: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(width, height) }
        set {
            width = newValue.first
            height = newValue.second
        }
    }

    func body(content: Content) -> some View {
        content.frame(maxWidth: width, maxHeight: height)
    }
}

/// The palette's material: system Liquid Glass on macOS 26, which brings its
/// own rim and shadow, and plain frost with a drawn edge before that.
private struct PaletteSurface: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: DesignTokens.Radius.palette, style: .continuous)
    }

    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content
                .clipShape(shape)
                .glassEffect(.regular, in: shape)
        } else {
            content
                .background(CommandOverlayVisualEffectView(material: colorScheme == .dark ? .hudWindow : .popover))
                .clipShape(shape)
                .overlay(
                    shape.strokeBorder(colorScheme == .dark ? Color.white.opacity(0.10) : Color.black.opacity(0.08), lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.18), radius: 24, x: 0, y: 12)
        }
    }
}

/// The pre-Tahoe frost. `.popover` rather than `.hudWindow` because hud is a
/// fixed dark plate: it ignores the window's appearance, so a light workspace
/// got a slab of night in the middle of it.
struct CommandOverlayVisualEffectView: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .popover

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        apply(to: view)
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        apply(to: nsView)
    }

    private func apply(to view: NSVisualEffectView) {
        view.material = material
        view.blendingMode = .withinWindow
        view.state = .active
    }
}
