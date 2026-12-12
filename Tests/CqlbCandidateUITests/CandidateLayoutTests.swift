import AppKit
import XCTest
import CqlbCore
@testable import CqlbCandidateUI

final class CandidateLayoutTests: XCTestCase {
    func testVerticalGlossColumnsStayPutAcrossShortCodes() async {
        await MainActor.run {
            var appearance = Config().appearance
            appearance.layout = .vertical
            appearance.showPreedit = true
            let view = CandidateView(frame: .zero)
            var page = EngineState.empty
            page.preedit = "p"
            page.candidates = [
                DisplayCandidate(text: "平", code: "p", annotation: "p", source: .main, gloss: "flat"),
                DisplayCandidate(text: "苹果", code: "pbgg", annotation: "pbgg", source: .main, gloss: "apple")
            ]
            view.update(state: page, appearance: appearance, maxWidth: 800)
            let initial = view.layout
            page.preedit = "pb"
            page.candidates[0] = DisplayCandidate(text: "排版", code: "pbg", annotation: "pbg",
                                                   source: .main, gloss: "typesetting")
            view.update(state: page, appearance: appearance, maxWidth: 800)
            XCTAssertEqual(view.layout.size, initial.size)
            XCTAssertEqual(view.layout.items.map(\.glossRect.minX), initial.items.map(\.glossRect.minX))
            XCTAssertEqual(view.layout.items[1].hint, "gg")

            page.highlightedIndex = 1
            XCTAssertTrue(view.update(state: page, appearance: appearance, maxWidth: 800))
            XCTAssertEqual(view.layout.highlightRect, view.layout.items[1].rect)
            page.preedit = "pbg"
            XCTAssertFalse(view.update(state: page, appearance: appearance, maxWidth: 800))
            XCTAssertEqual(view.layout.items[1].hint, "g")
            XCTAssertFalse(view.update(state: page, appearance: appearance, maxWidth: 160))
            XCTAssertLessThanOrEqual(view.layout.size.width, 160)
            appearance.fontSize = 28
            view.update(state: page, appearance: appearance, maxWidth: 800)
            XCTAssertGreaterThan(view.layout.size.height, initial.size.height)
            XCTAssertEqual(view.layout.size, CandidatePanelView.measure(
                state: page, appearance: appearance, maxWidth: 800))
        }
    }

    func testInlineAndAlignedGlossColumns() async throws {
        try await MainActor.run {
            var config = Config()
            config.functions.showEnglishGloss = true
            config.functions.emojiSuggestion = false
            config.appearance.candidateCount = 3
            let state = SampleCandidates.state(config: config)
            let view = CandidateView(frame: .zero)
            for orientation in Config.Appearance.Layout.allCases {
                config.appearance.layout = orientation
                view.update(state: state, appearance: config.appearance, maxWidth: 800)
                let items = view.layout.items
                XCTAssertEqual(items.map(\.gloss), ["apple", "Mac", "general rule"])
                let apple = try XCTUnwrap(items.first)
                XCTAssertEqual(apple.hint, "g")
                XCTAssertGreaterThan(apple.glossRect.minX, apple.rect.minX + apple.hintX)
                XCTAssertEqual(apple.rect.midY, apple.glossRect.midY)
                if orientation == .vertical {
                    XCTAssertEqual(Set(items.map { $0.glossRect.minX }).count, 1)
                }
            }
        }
    }

    func testWrappedRowsAndHitTargetsFitEvenWithNineLargeCandidates() async {
        await MainActor.run {
            var config = Config()
            config.functions.showEnglishGloss = true
            config.functions.reverseLookupDisplay = .both
            config.appearance.candidateCount = 9
            config.appearance.fontSize = 32
            config.appearance.showPreedit = true
            var state = SampleCandidates.state(config: config)
            let view = CandidateView(frame: .zero)
            for orientation in Config.Appearance.Layout.allCases {
                config.appearance.layout = orientation
                for width: CGFloat in [320, 530, 800] {
                    view.update(state: state, appearance: config.appearance, maxWidth: width)
                    let layout = view.layout
                    XCTAssertEqual(layout.items.count, 9)
                    XCTAssertLessThanOrEqual(layout.size.width, width)
                    XCTAssertTrue(layout.pagerNext.map { $0.x < layout.size.width } ?? false)
                    let bounds = NSRect(origin: .zero, size: layout.size)
                    for (i, item) in layout.items.enumerated() {
                        XCTAssertTrue(bounds.contains(item.rect))
                        XCTAssertEqual(item.index, "\(i + 1)")
                        XCTAssertFalse(layout.items.prefix(i).contains { $0.rect.intersects(item.rect) })
                        if !item.gloss.isEmpty {
                            XCTAssertTrue(item.rect.contains(item.glossRect))
                            let hit = NSPoint(x: item.glossRect.midX, y: item.glossRect.midY)
                            XCTAssertEqual(layout.index(at: hit), i)
                        }
                    }
                    if orientation == .horizontal {
                        XCTAssertGreaterThan(layout.items[0].glossRect.midY, layout.items[0].labelRect.midY)
                        XCTAssertGreaterThan(layout.items[8].rect.minY, layout.items[0].rect.minY)
                    }
                    let measured = CandidatePanelView.measure(state: state, appearance: config.appearance,
                                                             maxWidth: width)
                    XCTAssertEqual(measured, layout.size)
                    state.highlightedIndex = 8
                    view.update(state: state, appearance: config.appearance, maxWidth: width)
                    XCTAssertEqual(view.layout.highlightRect, layout.items[8].rect)
                    XCTAssertEqual(view.layout.items.map(\.rect), layout.items.map(\.rect))
                    state.highlightedIndex = 0
                }
            }
        }
    }

    func testNarrowPreviewBalancesRowsAndKeepsClicksOnTheChineseCandidate() async throws {
        try await MainActor.run {
            var config = Config()
            config.functions.showEnglishGloss = true
            let state = SampleCandidates.state(config: config)
            let view = CandidateView(frame: .zero)
            view.update(state: state, appearance: config.appearance, maxWidth: 480)
            let rows = Dictionary(grouping: view.layout.items, by: { $0.rect.minY })
            XCTAssertEqual(rows.count, 2)
            XCTAssertTrue(rows.values.allSatisfy { $0.count >= 2 })
            let last = try XCTUnwrap(view.layout.items.last)
            let hit = NSPoint(x: last.glossRect.midX, y: last.glossRect.midY)
            let index = try XCTUnwrap(view.layout.index(at: hit))
            XCTAssertEqual(state.candidates[index].text, "排版功能")
            XCTAssertNil(view.layout.index(at: .zero))
        }
    }

    func testPinyinThatStartsWithTheCodeKeepsItsFirstLetter() async throws {
        try await MainActor.run {
            var config = EngineConfig.default
            config.showEnglishGloss = true
            config.annotation = .pinyin
            let engine = Engine(resources: EngineResources(
                main: CodeTable(name: "main", entries: [Entry(text: "安", code: "a", weight: 1)]),
                pinyin: CodeTable(name: "pinyin", entries: [Entry(text: "安", code: "ian", weight: 1)]),
                english: nil, emoji: .empty, englishGlossary: CandidateGlossary(tsv: "安\tsafe")
            ), config: config)
            _ = engine.processKey(KeyEvent(char: "a"))
            let view = CandidateView(frame: .zero)
            view.update(state: engine.currentState(), appearance: Config().appearance, maxWidth: 800)
            let item = try XCTUnwrap(view.layout.items.first)
            XCTAssertEqual(item.hint, "")
            XCTAssertEqual(item.note, "an")
            XCTAssertEqual(item.gloss, "safe")
        }
    }

    func testLongGlossFitsNarrowPanelsWithoutTruncatingTheChineseWord() async throws {
        try await MainActor.run {
            var config = Config()
            config.appearance.fontSize = 32
            var state = EngineState.empty
            state.candidates = [
                DisplayCandidate(text: "三国演义", code: "sgyy", annotation: "", source: .main,
                                 gloss: "Romance of the Three Kingdoms")
            ]
            let view = CandidateView(frame: .zero)
            for orientation in Config.Appearance.Layout.allCases {
                config.appearance.layout = orientation
                view.update(state: state, appearance: config.appearance, maxWidth: 240)
                let item = try XCTUnwrap(view.layout.items.first)
                XCTAssertEqual(item.text, "三国演义")
                XCTAssertTrue(item.gloss.hasSuffix("…"))
                XCTAssertTrue(item.rect.contains(item.glossRect))
                XCTAssertLessThanOrEqual(view.layout.size.width, 240)
                XCTAssertEqual(view.layout.index(at: NSPoint(x: item.glossRect.midX, y: item.glossRect.midY)), 0)
            }
        }
    }

    func testEnglishPreviewCanSelectEachWordViaItsChineseHint() async {
        await MainActor.run {
            var config = Config()
            let view = CandidateView(frame: .zero)
            for scheme in Scheme.allCases {
                config.scheme = scheme
                config.functions.showChineseGloss = false
                let plain = SampleCandidates.state(config: config, english: true)
                XCTAssertTrue(plain.candidates.allSatisfy { $0.gloss == nil })
                config.functions.showChineseGloss = true
                let state = SampleCandidates.state(config: config, english: true)
                XCTAssertEqual(state.preedit, "\(scheme.englishPrefix)apple")
                for orientation in Config.Appearance.Layout.allCases {
                    config.appearance.layout = orientation
                    view.update(state: state, appearance: config.appearance, maxWidth: 400)
                    let layout = view.layout
                    XCTAssertEqual(layout.chip, "英文")
                    XCTAssertEqual(layout.items.first?.text, "apple")
                    XCTAssertEqual(layout.items.first?.gloss, "苹果")
                    for (index, item) in layout.items.enumerated() {
                        XCTAssertFalse(item.gloss.isEmpty)
                        XCTAssertTrue(item.rect.contains(item.glossRect))
                        let point = NSPoint(x: item.glossRect.midX, y: item.glossRect.midY)
                        XCTAssertEqual(layout.index(at: point), index)
                        XCTAssertEqual(item.text, state.candidates[index].text)
                    }
                }
            }
        }
    }

    func testUntranslatedEnglishCandidateKeepsItsNeighborsBaseline() async {
        await MainActor.run {
            var state = EngineState.empty
            state.isEnglishMode = true
            state.preedit = "'app"
            state.candidates = [
                DisplayCandidate(text: "apple", code: "apple", annotation: "", source: .english, gloss: "苹果"),
                DisplayCandidate(text: "appro", code: "appro", annotation: "", source: .english),
            ]
            let view = CandidateView(frame: .zero)
            view.update(state: state, appearance: Config().appearance, maxWidth: 192)
            let items = view.layout.items
            XCTAssertGreaterThan(items[0].glossRect.midY, items[0].labelRect.midY)
            XCTAssertEqual(items[0].labelRect.midY, items[1].labelRect.midY)
            XCTAssertEqual(view.layout.index(at: NSPoint(x: items[1].rect.midX, y: items[0].glossRect.midY)), 1)
        }
    }

    func testMouseDownOnSecondLineCommitsOnlyTheClickedWord() async throws {
        try await MainActor.run {
            var config = EngineConfig.default
            config.showEnglishGloss = true
            let engine = Engine(resources: EngineResources(
                main: CodeTable(name: "main", entries: [
                    Entry(text: "苹果", code: "pbgg", weight: 1),
                    Entry(text: "苹果派", code: "pbgp", weight: 1),
                ]),
                pinyin: nil, english: nil, emoji: .empty,
                englishGlossary: CandidateGlossary(tsv: "苹果\tapple\n苹果派\tapple pie")
            ), config: config)
            for key in "pbg" { _ = engine.processKey(KeyEvent(char: key)) }
            let view = CandidateView(frame: .zero)
            view.update(state: engine.currentState(), appearance: Config().appearance, maxWidth: 200)
            view.frame.size = view.layout.size
            let pie = try XCTUnwrap(view.layout.items.last)
            XCTAssertEqual(pie.gloss, "apple pie")
            XCTAssertGreaterThan(pie.glossRect.midY, pie.labelRect.midY)
            var committed: String?
            view.onSelect = { index in
                if case .commit(let word, _) = engine.selectCandidate(at: index) { committed = word }
            }
            let point = NSPoint(x: pie.glossRect.midX, y: pie.glossRect.midY)
            let click = try XCTUnwrap(NSEvent.mouseEvent(
                with: .leftMouseDown, location: view.convert(point, to: nil), modifierFlags: [],
                timestamp: 0, windowNumber: 0, context: nil, eventNumber: 1, clickCount: 1, pressure: 1
            ))
            view.mouseDown(with: click)
            XCTAssertEqual(committed, "苹果派")
            XCTAssertTrue(engine.currentState().preedit.isEmpty)
        }
    }
}
