import AppKit
import CqlbCore

/// Geometry of one candidate page. Computed once per update and used for
/// sizing, drawing and hit-testing alike, so the three can never disagree
/// (sizing used to re-implement the draw logic and drifted from it).
struct CandidateLayout {
    struct Item {
        var rect: NSRect = .zero          // hit area and highlight frame
        var labelRect: NSRect = .zero
        var glossRect: NSRect = .zero
        var labelWidth: CGFloat = 0
        var glossWidth: CGFloat = 0
        var gloss: String = ""
        var index: String = ""
        var text: String = ""
        var hint: String = ""             // emphasized: keys still to type
        var note: String = ""             // secondary annotation
        var indexX: CGFloat = 0
        var textX: CGFloat = 0
        var hintX: CGFloat = 0
        var noteX: CGFloat = 0

        func inlineWidth(gap: CGFloat) -> CGFloat {
            labelWidth + (gloss.isEmpty ? 0 : gap + glossWidth)
        }
    }

    var size: NSSize = .zero
    var items: [Item] = []
    var highlightRect: NSRect = .zero
    var panelRadius: CGFloat = 14
    var itemRadius: CGFloat = 9
    var rowHeight: CGFloat = 30
    /// Header row (mode chip + preedit); nil when hidden.
    var headerRect: NSRect?
    var chip: String = ""
    var chipRect: NSRect = .zero
    var preeditX: CGFloat = 0
    /// Page indicator glyph origins; nil when there is a single page.
    var pagerPrev: NSPoint?
    var pagerNext: NSPoint?

    func index(at point: NSPoint) -> Int? {
        items.firstIndex { $0.rect.contains(point) }
    }
}

final class CandidateView: NSView {
    private var state: EngineState = .empty
    private(set) var layout = CandidateLayout()
    private var lastAppearance: Config.Appearance?
    private var lastMaxWidth: CGFloat = 0

    private struct Metric: Hashable {
        let text: String
        let font: NSFont
    }
    private var widths: [Metric: CGFloat] = [:]

    private var candidateFont = NSFont.systemFont(ofSize: 18, weight: .medium)
    private var indexFont = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
    private var hintFont = NSFont.monospacedSystemFont(ofSize: 11, weight: .semibold)
    private var noteFont = NSFont.systemFont(ofSize: 11, weight: .regular)
    private var glossFont = NSFont.systemFont(ofSize: 12)
    private var preeditFont = NSFont.monospacedSystemFont(ofSize: 13, weight: .medium)
    private var chipFont = NSFont.systemFont(ofSize: 10, weight: .semibold)
    private var pagerFont = NSFont.systemFont(ofSize: 13, weight: .semibold)
    private var accent: NSColor = .systemRed
    private var horizontal = true
    private var showPreedit = false

    override var isFlipped: Bool { true }

    /// Called with the page-relative index of a clicked candidate.
    var onSelect: ((Int) -> Void)?

    // The panel never becomes key (clicking must not take focus from the
    // text client), so the first click has to be delivered directly.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if let index = layout.index(at: point) {
            onSelect?(index)
        }
    }

    /// True only for a move within an unchanged page. In particular the
    /// same words with a longer typed prefix can have different key hints.
    @discardableResult
    func update(state: EngineState, appearance: Config.Appearance, maxWidth: CGFloat) -> Bool {
        var previous = self.state
        previous.highlightedIndex = state.highlightedIndex
        if lastAppearance == appearance, lastMaxWidth == maxWidth, previous == state {
            let index = state.highlightedIndex
            guard self.state.highlightedIndex != index else { return false }
            self.state.highlightedIndex = index
            setNeedsDisplay(layout.highlightRect)
            layout.highlightRect = layout.items.indices.contains(index) ? layout.items[index].rect : .zero
            setNeedsDisplay(layout.highlightRect)
            return true
        }
        self.state = state
        accent = appearance.accentColor.nsColor
        horizontal = (appearance.layout == .horizontal)
        showPreedit = appearance.showPreedit
        if lastAppearance?.font != appearance.font || lastAppearance?.fontSize != appearance.fontSize {
            applyFont(appearance)
            widths.removeAll(keepingCapacity: true)
        }
        lastAppearance = appearance
        lastMaxWidth = maxWidth
        layout = computeLayout(maxWidth: maxWidth)
        needsDisplay = true
        return false
    }

    private func applyFont(_ appearance: Config.Appearance) {
        let size = min(max(appearance.fontSize, 10), 32)
        // Font names come from user-editable config. Fall back instead of
        // rendering with a missing font after machines or macOS versions
        // differ from the one where the setting was saved.
        candidateFont = NSFont(name: appearance.font, size: size)
            ?? NSFont.systemFont(ofSize: size, weight: .medium)
        let small = max(10, (size * 0.68).rounded())
        indexFont = NSFont.monospacedDigitSystemFont(ofSize: small, weight: .medium)
        hintFont = NSFont.monospacedSystemFont(ofSize: small, weight: .semibold)
        noteFont = NSFont.systemFont(ofSize: small, weight: .regular)
        glossFont = NSFont.systemFont(ofSize: max(10, (size * 0.75).rounded()))
        preeditFont = NSFont.monospacedSystemFont(ofSize: max(11, size - 4), weight: .medium)
        chipFont = NSFont.systemFont(ofSize: max(9, small - 1), weight: .semibold)
        pagerFont = NSFont.systemFont(ofSize: max(12, size - 3), weight: .semibold)
    }

    // MARK: Annotation

    /// Split a candidate's annotation into an emphasized "hint" and a
    /// secondary "note".
    ///
    /// For main-table candidates the hint is the part of the code *not yet
    /// typed* — the keys that would select this candidate — rather than the
    /// full code, whose typed prefix only repeats the preedit. For pinyin
    /// reverse lookup the annotation (the word's cqlb code) is the answer the
    /// user is looking for, so all of it is the hint.
    private func annotationParts(_ c: DisplayCandidate, typedLength: Int) -> (hint: String, note: String) {
        guard !c.annotation.isEmpty else { return ("", "") }
        switch c.source {
        case .main:
            // A reading can start with the code itself (安: a / an).
            // Never treat the first letter of a pronunciation as a hint.
            guard state.annotationMode == .code || state.annotationMode == .both else {
                return ("", c.annotation)
            }
            let note = String(c.annotation.dropFirst(c.code.count)).trimmingCharacters(in: .whitespaces)
            let hint = String(c.code.dropFirst(min(typedLength, c.code.count)))
            return (hint, note)
        case .pinyin:
            return (c.annotation, "")
        default:
            return ("", c.annotation)
        }
    }

    // MARK: Layout

    private func width(_ s: String, _ font: NSFont) -> CGFloat {
        guard !s.isEmpty else { return 0 }
        // Short labels, index digits and hints recur across pages. Exclude
        // preedit (including literal URLs) and long user phrases from storage.
        let cacheable = font !== preeditFont && s.utf8.count <= 96
        let key = Metric(text: s, font: font)
        if cacheable, let cached = widths[key] { return cached }
        let measured = ceil((s as NSString).size(withAttributes: [.font: font]).width)
        if cacheable {
            if widths.count >= 2048 { widths.removeAll(keepingCapacity: true) }
            widths[key] = measured
        }
        return measured
    }

    private func fitted(_ text: String, font: NSFont, within available: CGFloat,
                        measured: CGFloat? = nil) -> (text: String, width: CGFloat) {
        let fullWidth = measured ?? width(text, font)
        guard fullWidth > available else { return (text, fullWidth) }
        let ellipsis = "…"
        var used = width(ellipsis, font)
        guard used <= available else { return ("", 0) }
        var prefix = ""
        for ch in text {
            let next = prefix + String(ch)
            let w = width(next + ellipsis, font)
            if w > available { break }
            prefix = next
            used = w
        }
        return (prefix + ellipsis, used)
    }

    /// A greedy wrap can put five candidates on one row and just one on the
    /// next. Find the smallest width that still fits the same number of rows.
    /// There are at most nine items, and no text needs to be measured again.
    private func balancedWidth(_ widths: [CGFloat], gap: CGFloat, limit: CGFloat) -> CGFloat {
        func rows(at width: CGFloat) -> Int {
            var count = 1, x: CGFloat = 0
            for w in widths {
                if x > 0 && x + w > width {
                    count += 1
                    x = 0
                }
                x += w + gap
            }
            return count
        }
        let count = rows(at: limit)
        guard count > 1 else { return limit }
        var low = widths.max() ?? 0, high = floor(limit)
        while low < high {
            let mid = floor((low + high) / 2)
            if rows(at: mid) > count { low = mid + 1 } else { high = mid }
        }
        return high
    }

    private func computeLayout(maxWidth: CGFloat) -> CandidateLayout {
        var l = CandidateLayout()
        let pad: CGFloat = 6
        let itemPad: CGFloat = state.candidates.contains { $0.gloss != nil } ? 9 : 11
        let limit = max(160, min(maxWidth, horizontal ? 800 : 520))
        let pointSize = candidateFont.pointSize
        let rowH = ceil(max(28, pointSize + 14))

        // Header: always in pinyin / English / raw modes (the inline preedit
        // hides the mode prefix, so the chip is the only mode cue) and when
        // there is nothing else to show; in main mode only if enabled.
        let hasCandidates = !state.candidates.isEmpty
        let modal = state.keepsPreeditWithoutCandidates
        let showHeader = !state.preedit.isEmpty && (showPreedit || modal || !hasCandidates)
        let headerH: CGFloat = showHeader ? ceil(max(22, pointSize + 6)) : 0
        var headerW: CGFloat = 0
        if showHeader {
            if state.isPinyinMode { l.chip = "拼音" }
            else if state.isEnglishMode { l.chip = "英文" }
            else if state.isRawMode { l.chip = "原样" }
            var x = pad + itemPad - 2
            if !l.chip.isEmpty {
                let w = width(l.chip, chipFont) + 10
                let h = ceil(chipFont.pointSize + 6)
                l.chipRect = NSRect(x: x, y: pad + (headerH - h) / 2, width: w, height: h)
                x += w + 7
            }
            l.preeditX = x
            headerW = x + width(state.preedit, preeditFont) + itemPad + pad
        }

        let paged = state.hasPrevPage || state.hasNextPage
        let glyphW = width("‹", pagerFont)
        let pagerW = horizontal && paged ? 2 * glyphW + 21 : 0
        let top = pad + headerH + (showHeader && hasCandidates ? 2 : 0)
        let contentLimit = limit - 2 * pad
        let indexColumn = width("8", indexFont)
        let typedLength = state.preedit.count
        var items: [CandidateLayout.Item] = []
        items.reserveCapacity(state.candidates.count)

        for (i, c) in state.candidates.enumerated() {
            var item = CandidateLayout.Item()
            item.index = "\(i + 1)"
            item.indexX = itemPad
            item.textX = itemPad + indexColumn + 6
            let parts = annotationParts(c, typedLength: typedLength)
            // Bound pathological user phrases and annotations before laying
            // out rows. Keep the selection number and room for the candidate.
            let limit = contentLimit - (i == state.candidates.count - 1 ? pagerW : 0)
            let space = limit - item.textX - itemPad
            let textWidth = width(c.text, candidateFont)
            let reserved = min(textWidth, max(pointSize * 2, space / 2))
            let hint = fitted(parts.hint, font: hintFont, within: space - reserved - 6)
            let hintWidth = hint.text.isEmpty ? 0 : hint.width + 6
            let note = fitted(parts.note, font: noteFont, within: space - reserved - hintWidth - 6)
            let noteWidth = note.text.isEmpty ? 0 : note.width + 6
            let label = fitted(c.text, font: candidateFont, within: space - hintWidth - noteWidth,
                               measured: textWidth)
            item.text = label.text
            item.hint = hint.text
            item.note = note.text
            item.hintX = item.textX + label.width + 6
            item.noteX = item.hintX + hintWidth
            item.labelWidth = item.noteX - 6 + noteWidth + itemPad
            (item.gloss, item.glossWidth) = fitted(c.gloss ?? "", font: glossFont,
                                                  within: limit - 2 * itemPad)
            items.append(item)
        }

        let widestLabel = items.map(\.labelWidth).max() ?? 0
        let widestGloss = items.map(\.glossWidth).max() ?? 0
        let hasGloss = widestGloss > 0
        let gap: CGFloat = horizontal ? 8 : 18
        let itemGap: CGFloat = 2
        let inlineWidth = items.reduce(CGFloat(0)) { $0 + $1.inlineWidth(gap: gap) }
            + CGFloat(max(0, items.count - 1)) * itemGap + pagerW
        let columnWidth = widestLabel + (hasGloss ? gap + widestGloss : 0)
        // Decide once for the entire page. Moving the highlight must not
        // shift the gloss column or move any other candidate under a click.
        let stacked = hasGloss && (horizontal ? inlineWidth : columnWidth) > contentLimit
        let extra = stacked ? ceil(glossFont.ascender - glossFont.descender) + 2 : 0
        let rowHeight = rowH + extra
        l.rowHeight = rowHeight
        // A few pixels of variation in gloss width used to resize the glass
        // window on nearly every key. Give multi-row pages a stable pair of
        // columns, growing for long words and still stacking on small screens.
        let columns = !horizontal && hasGloss && !stacked && items.count > 1
        let minWidth = columns ? ceil(13 * pointSize) : 96
        let verticalWidth = min(contentLimit, max(
            minWidth, headerW - pad * 2, stacked ? max(widestLabel, widestGloss + 2 * itemPad) : columnWidth
        ))
        let labelColumn = columns
            ? max(widestLabel, min(ceil(6 * pointSize), verticalWidth - gap - widestGloss))
            : widestLabel
        let widths = items.enumerated().map { i, item -> CGFloat in
            guard horizontal else { return verticalWidth }
            let w = stacked ? max(item.labelWidth, item.glossWidth + 2 * itemPad) : item.inlineWidth(gap: gap)
            return w + (i == items.count - 1 ? pagerW : 0)
        }
        let rowLimit = horizontal ? balancedWidth(widths, gap: itemGap, limit: contentLimit) : contentLimit
        var x = pad, y = top, right = pad
        for i in items.indices {
            var item = items[i]
            let w = widths[i] - (i == items.count - 1 ? pagerW : 0)
            if horizontal, x > pad, x + widths[i] > pad + rowLimit {
                // A narrow display or large font can still overflow after
                // stacking. Wrap whole click targets, keeping their numbers.
                x = pad
                y += rowHeight + 2
            }
            item.rect = NSRect(x: x, y: y, width: w, height: rowHeight)
            item.labelRect = item.rect
            // In a stacked horizontal row, even an untranslated candidate
            // shares its neighbors' baseline. Its whole cell stays clickable.
            if stacked && (horizontal || !item.gloss.isEmpty) {
                item.labelRect.size.height = rowH - 4
            }
            if !item.gloss.isEmpty {
                if stacked {
                    let dx = horizontal ? (w - item.labelWidth) / 2 : 0
                    item.labelRect.origin.x += dx
                    item.labelRect.size.width -= dx
                    let gx = horizontal ? (w - item.glossWidth) / 2 : item.textX
                    item.glossRect = NSRect(x: x + min(gx, w - itemPad - item.glossWidth),
                                            y: y + rowH - 5, width: item.glossWidth, height: extra)
                } else {
                    let gx = (horizontal ? item.labelWidth : labelColumn) - itemPad + gap
                    item.glossRect = NSRect(x: x + gx, y: y, width: item.glossWidth, height: rowHeight)
                }
            }
            items[i] = item
            right = max(right, x + widths[i])
            if horizontal { x += w + itemGap } else { y += rowHeight }
        }

        if !hasCandidates {
            l.size = NSSize(width: min(max(headerW, 80), limit), height: pad + headerH + pad)
            l.panelRadius = min(l.size.height / 2, 14)
        } else if horizontal {
            if paged {
                l.pagerPrev = NSPoint(x: x + 6, y: y)
                l.pagerNext = NSPoint(x: x + 6 + glyphW + 7, y: y)
            }
            let compact = !stacked && y == top
            l.size = NSSize(width: min(max(right + pad, headerW), limit), height: y + rowHeight + pad)
            l.itemRadius = compact ? rowHeight / 2 : 10
            l.panelRadius = compact && !showHeader ? l.size.height / 2 : 16
        } else {
            if paged {
                let mid = pad + verticalWidth / 2
                let pagerH = ceil(pagerFont.pointSize + 8)
                let pagerY = y - (rowHeight - pagerH) / 2
                l.pagerPrev = NSPoint(x: mid - glyphW - 7, y: pagerY)
                l.pagerNext = NSPoint(x: mid + 7, y: pagerY)
                y += pagerH
            }
            l.size = NSSize(width: verticalWidth + 2 * pad, height: y + pad)
            l.itemRadius = 10
            l.panelRadius = l.itemRadius + pad
        }

        if showHeader {
            l.headerRect = NSRect(x: 0, y: pad, width: l.size.width, height: headerH)
        }
        l.items = items
        if items.indices.contains(state.highlightedIndex) {
            l.highlightRect = items[state.highlightedIndex].rect
        }
        return l
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        let l = layout

        if let header = l.headerRect {
            if !l.chip.isEmpty {
                accent.withAlphaComponent(0.18).setFill()
                NSBezierPath(roundedRect: l.chipRect, xRadius: l.chipRect.height / 2, yRadius: l.chipRect.height / 2).fill()
                drawText(l.chip, font: chipFont, color: accent,
                         x: l.chipRect.minX + 5, centeredIn: l.chipRect)
            }
            drawText(state.preedit, font: preeditFont, color: accent, x: l.preeditX, centeredIn: header)
        }

        for (i, item) in l.items.enumerated() {
            guard item.rect.intersects(dirtyRect) else { continue }
            let on = i == state.highlightedIndex
            // Text over the accent pill is white; elsewhere it uses the
            // semantic label colors so it adapts to light/dark.
            let primary: NSColor = on ? .white : .labelColor
            let dim: NSColor = on ? NSColor.white.withAlphaComponent(0.72) : .secondaryLabelColor
            let strong: NSColor = on ? .white : accent
            let r = item.labelRect
            drawText(item.index, font: indexFont, color: dim, x: r.minX + item.indexX, centeredIn: r)
            drawText(item.text, font: candidateFont, color: primary, x: r.minX + item.textX, centeredIn: r)
            if !item.hint.isEmpty {
                drawText(item.hint, font: hintFont, color: strong, x: r.minX + item.hintX, centeredIn: r)
            }
            if !item.gloss.isEmpty {
                drawText(item.gloss, font: glossFont, color: on ? .white : .secondaryLabelColor,
                         x: item.glossRect.minX, centeredIn: item.glossRect)
            }
            if !item.note.isEmpty {
                drawText(item.note, font: noteFont, color: dim, x: r.minX + item.noteX, centeredIn: r)
            }
        }

        if let prev = l.pagerPrev, let next = l.pagerNext {
            let box = NSRect(x: 0, y: prev.y, width: 0, height: l.rowHeight)
            drawText("‹", font: pagerFont,
                     color: state.hasPrevPage ? .secondaryLabelColor : .quaternaryLabelColor,
                     x: prev.x, centeredIn: box)
            drawText("›", font: pagerFont,
                     color: state.hasNextPage ? .secondaryLabelColor : .quaternaryLabelColor,
                     x: next.x, centeredIn: box)
        }
    }

    /// Draw `text` at `x`, vertically centered in `box` by line height.
    private func drawText(_ text: String, font: NSFont, color: NSColor, x: CGFloat, centeredIn box: NSRect) {
        let lineH = font.ascender - font.descender
        (text as NSString).draw(
            at: NSPoint(x: x, y: box.minY + (box.height - lineH) / 2),
            withAttributes: [.font: font, .foregroundColor: color]
        )
    }
}
