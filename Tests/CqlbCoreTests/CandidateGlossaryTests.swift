import XCTest
@testable import CqlbCore

final class CandidateGlossaryTests: XCTestCase {
    private var dicts: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Dicts")
    }

    func testUTF8LineBoundariesAndWholeWordMatches() {
        for ending in ["", "\n"] {
            let glossary = CandidateGlossary(tsv: "# credits\n一\tone\n苹果\tapple\n苹果派\tapple pie\n𠮷\tlucky" + ending)
            XCTAssertEqual(glossary["一"], "one")
            XCTAssertEqual(glossary["苹果"], "apple")
            XCTAssertEqual(glossary["苹果派"], "apple pie")
            XCTAssertEqual(glossary["𠮷"], "lucky")
            for key in ["", "苹", "苹果树", "苹果派对", "银行", "𱌶"] {
                XCTAssertNil(glossary[key])
            }
        }
        XCTAssertNil(CandidateGlossary(tsv: "")["苹果"])
    }

    func testLegacyConfigAndRoundTrip() throws {
        var config = ConfigStore.decode(Data(#"{"functions":{"reverseLookupDisplay":"none","tempEnglish":false}}"#.utf8))
        XCTAssertFalse(EngineConfig.from(config).showEnglishGloss)
        XCTAssertFalse(EngineConfig.from(config).showChineseGloss)
        config.functions.showEnglishGloss = true
        config.functions.showChineseGloss = true
        let loaded = ConfigStore.decode(try JSONEncoder().encode(config))
        XCTAssertEqual(loaded, config)
        let engine = EngineConfig.from(loaded)
        XCTAssertTrue(engine.showEnglishGloss)
        XCTAssertTrue(engine.showChineseGloss)
        XCTAssertEqual(engine.annotation, .none)
        XCTAssertFalse(engine.enableTempEnglish)
    }

    func testShippedGlossariesHaveUniqueKeysInByteOrder() throws {
        for file in ["english_gloss.tsv", "chinese_gloss.tsv"] {
            try checkGlossary(dicts.appendingPathComponent(file))
        }
    }

    private func checkGlossary(_ url: URL) throws {
        // One misplaced line can make several neighbors invisible to binary search.
        let file = try String(contentsOf: url, encoding: .utf8)
        var previous: Substring = ""
        for line in file.split(separator: "\n") where !line.hasPrefix("#") {
            let pair = line.split(separator: "\t", omittingEmptySubsequences: false)
            guard pair.count == 2, !pair[1].isEmpty, previous.utf8.lexicographicallyPrecedes(pair[0].utf8) else {
                return XCTFail("Invalid or unordered glossary row after \(previous): \(line)")
            }
            previous = pair[0]
        }
        XCTAssertFalse(previous.isEmpty)
    }

    func testTemporaryEnglishWithShippedCompletions() throws {
        let dictionary = try DictLoader.load(from: dicts.appendingPathComponent("english.dict.yaml"))
        let glossary = try CandidateGlossary(contentsOf: dicts.appendingPathComponent("chinese_gloss.tsv"))
        let resources = EngineResources(
            main: CodeTable(name: "main", entries: []), pinyin: nil, english: dictionary,
            emoji: .empty, chineseGlossary: glossary
        )
        for scheme in Scheme.allCases {
            var config = EngineConfig.default
            config.scheme = scheme
            config.annotation = .none
            let engine = Engine(resources: resources, config: config)
            let prefix = String(scheme.englishPrefix)
            engine.type(prefix + "apple")
            let original = engine.currentState()
            XCTAssertTrue(original.isEnglishMode)
            XCTAssertTrue(original.candidates.allSatisfy { $0.gloss == nil })
            engine.config.showChineseGloss = true
            let state = engine.currentState()
            XCTAssertEqual(original.candidates.map(\.text), state.candidates.map(\.text))
            XCTAssertEqual(state.candidates.first?.text, "apple")
            XCTAssertEqual(state.candidates.first?.gloss, "苹果")
            XCTAssertEqual(state.preedit, prefix + "apple")
            XCTAssertEqual(committed(engine.press(.enter)), "apple")

            engine.type(prefix + "app")
            let choices = engine.currentState().candidates
            let apple = try XCTUnwrap(choices.firstIndex { $0.text == "apple" })
            XCTAssertEqual(choices[apple].gloss, "苹果")
            XCTAssertEqual(choices.first { $0.text == "apply" }?.gloss, "申请")
            XCTAssertEqual(committed(engine.type(String(apple + 1))), "")
            XCTAssertEqual(engine.currentState().preedit, prefix + "apple ")
            XCTAssertEqual(committed(engine.press(.enter)), "apple")

            engine.type(prefix + "app")
            _ = engine.press(.arrowDown)
            XCTAssertEqual(engine.currentState().highlightedIndex, apple)
            _ = engine.press(.tab)
            XCTAssertEqual(engine.currentState().preedit, prefix + "apple ")
            XCTAssertEqual(committed(engine.press(.enter)), "apple")

            engine.type(prefix + "app")
            _ = engine.press(.arrowDown)
            XCTAssertEqual(committed(engine.press(.enter)), "app")

            engine.type(prefix + "Hello")
            XCTAssertTrue(engine.currentState().candidates.contains { $0.text == "Hello" && $0.gloss == "你好" })
            _ = engine.press(.space)
            XCTAssertTrue(engine.currentState().candidates.isEmpty)
            engine.type("worl")
            let page = engine.currentState().candidates
            let world = try XCTUnwrap(page.firstIndex { $0.text == "world" })
            XCTAssertEqual(page[world].gloss, "世界")
            XCTAssertNil(committed(engine.selectCandidate(at: world)))
            XCTAssertEqual(committed(engine.press(.enter)), "Hello world")

            engine.type(prefix + "appl")
            XCTAssertEqual(committed(engine.press(.enter)), "appl")
        }
    }

    func testEnglishGlossesFollowPageAndCaseAndNeverReplaceInput() {
        var config = EngineConfig.default
        config.candidateCount = 2
        config.showChineseGloss = true
        var resources = EngineResources(
            main: CodeTable(name: "main", entries: [Entry(text: "苹果", code: "a", weight: 1)]),
            pinyin: nil, english: CodeTable(name: "test", entries: [
                Entry(text: "US", code: "Us", weight: 2),
                Entry(text: "Us", code: "Us", weight: 1),
                Entry(text: "Unknownword", code: "Uzz", weight: 1),
            ]), emoji: .empty, englishGlossary: CandidateGlossary(tsv: "苹果\tapple")
        )
        let missing = Engine(resources: resources, config: config)
        missing.type("'U")
        XCTAssertTrue(missing.currentState().candidates.allSatisfy { $0.gloss == nil })
        XCTAssertEqual(committed(missing.press(.enter)), "U")

        resources.chineseGlossary = CandidateGlossary(tsv: "US\t美国\nus\t我们")
        let engine = Engine(resources: resources, config: config)
        engine.type("a")
        XCTAssertNil(engine.currentState().candidates.first?.gloss)
        XCTAssertEqual(committed(engine.press(.space)), "苹果")
        engine.type("'U")
        XCTAssertEqual(engine.currentState().candidates.map(\.gloss), ["美国", "我们"])
        _ = engine.press(.pageDown)
        XCTAssertEqual(engine.currentState().candidates.map(\.gloss), [nil])
        _ = engine.press(.pageUp)
        engine.config.showChineseGloss = false
        XCTAssertTrue(engine.currentState().candidates.allSatisfy { $0.gloss == nil })
        engine.config.showChineseGloss = true
        engine.type("1")
        XCTAssertEqual(committed(engine.press(.enter)), "US")
        engine.config.enableTempEnglish = false
        engine.type("'")
        XCTAssertFalse(engine.currentState().isEnglishMode)
    }

    func testShippedDictionariesAndChineseCommitPaths() throws {
        let glossary = try CandidateGlossary(contentsOf: dicts.appendingPathComponent("english_gloss.tsv"))
        XCTAssertEqual(glossary["银行"], "bank")
        XCTAssertEqual(glossary["程序员"], "programmer")
        XCTAssertEqual(glossary["蘋果"], "apple")
        // These exercise gaps in the source dictionary and legitimate short
        // meanings that the raw dictionary's metadata filter would discard.
        XCTAssertEqual(glossary["很多"], "many")
        XCTAssertEqual(glossary["自己"], "oneself")
        XCTAssertEqual(glossary["打电话"], "make a call")
        XCTAssertEqual(glossary["软件工程"], "software engineering")
        XCTAssertEqual(glossary["吗"], "question particle")
        let pinyin = try DictLoader.load(from: dicts.appendingPathComponent("ipinyin.dict.yaml"))
        let emoji = try EmojiDict.load(from: [dicts.appendingPathComponent("emoji_word.txt")])
        for scheme in Scheme.allCases {
            let main = try DictLoader.load(from: dicts.appendingPathComponent(scheme.dictFile))
            var config = EngineConfig.default
            config.scheme = scheme
            let engine = Engine(resources: EngineResources(
                main: main, pinyin: pinyin, english: nil, emoji: emoji, englishGlossary: glossary
            ), config: config)
            engine.type("pbg")
            let plain = engine.currentState().candidates
            XCTAssertTrue(plain.allSatisfy { $0.gloss == nil })
            engine.config.showEnglishGloss = true
            let annotated = engine.currentState().candidates
            XCTAssertEqual(plain.map(\.text), annotated.map(\.text))
            XCTAssertEqual(plain.map(\.annotation), annotated.map(\.annotation))
            XCTAssertEqual(annotated.first?.text, "苹果")
            XCTAssertEqual(annotated.first?.gloss, "apple")
            XCTAssertEqual(annotated.filter { $0.source == .emoji }.map(\.text), ["🍎", "🍏"])
            XCTAssertTrue(annotated.filter { $0.source == .emoji }.allSatisfy { $0.gloss == nil })
            XCTAssertEqual(committed(engine.press(.space)), "苹果")
            XCTAssertEqual(committed(engine.type("pbg1")), "苹果")
            XCTAssertEqual(committed(engine.type("pbg2")), "🍎")
            XCTAssertEqual(committed(engine.type("pbgg")), "苹果")
            engine.type("pbg")
            XCTAssertEqual(committed(engine.press(.enter)), "pbg")
            engine.type("ipingguo")
            let state = engine.currentState()
            XCTAssertTrue(state.isPinyinMode)
            let index = try XCTUnwrap(state.candidates.firstIndex { $0.text == "苹果" })
            XCTAssertEqual(state.candidates[index].gloss, "apple")
            XCTAssertEqual(state.candidates[index].annotation, "pbgg")
            XCTAssertEqual(committed(engine.selectCandidate(at: index)), "苹果")

            engine.type("iziji")
            let words = engine.currentState().candidates
            let selfIndex = try XCTUnwrap(words.firstIndex { $0.text == "自己" })
            XCTAssertEqual(words[selfIndex].gloss, "oneself")
            XCTAssertEqual(committed(engine.selectCandidate(at: selfIndex)), "自己")
        }
    }

    func testPagingMissingWordsAndAnnotationIndependence() {
        let main = CodeTable(name: "test", entries: [
            Entry(text: "苹果", code: "ab", weight: 1),
            Entry(text: "苹果树", code: "ac", weight: 1),
            Entry(text: "苹果派", code: "ad", weight: 1),
        ])
        let py = CodeTable(name: "py", entries: [Entry(text: "苹果", code: "ipingguo", weight: 1)])
        let resources = EngineResources(
            main: main, pinyin: py, english: nil, emoji: .empty,
            englishGlossary: CandidateGlossary(tsv: "苹果\tapple\n苹果派\tapple pie")
        )
        for mode in Config.Functions.ReverseLookup.allCases {
            var config = Config()
            config.appearance.candidateCount = 2
            config.functions.reverseLookupDisplay = mode
            config.functions.showEnglishGloss = true
            let engine = Engine(resources: resources, config: .from(config))
            engine.type("a")
            XCTAssertEqual(engine.currentState().candidates.map(\.gloss), ["apple", nil])
            XCTAssertEqual(committed(engine.type("3")), "")
            XCTAssertEqual(engine.currentState().preedit, "a")
            engine.type("=")
            XCTAssertEqual(engine.currentState().candidates.map(\.gloss), ["apple pie"])
            engine.config.showEnglishGloss = false
            XCTAssertNil(engine.currentState().candidates.first?.gloss)
            XCTAssertEqual(committed(engine.type("1")), "苹果派")
        }
    }

    func testMissingResourceAndNonChineseModes() {
        var config = EngineConfig.default
        config.showEnglishGloss = true
        var resources = EngineResources(
            main: CodeTable(name: "test", entries: [Entry(text: "苹果", code: "a", weight: 1)]),
            pinyin: nil,
            english: CodeTable(name: "en", entries: [Entry(text: "apple", code: "apple", weight: 1)]),
            emoji: .empty
        )
        let missing = Engine(resources: resources, config: config)
        missing.type("a")
        XCTAssertNil(missing.currentState().candidates.first?.gloss)
        XCTAssertEqual(committed(missing.press(.space)), "苹果")

        resources.englishGlossary = CandidateGlossary(tsv: "apple\tignored")
        let engine = Engine(resources: resources, config: config)
        engine.type("'app")
        XCTAssertEqual(engine.currentState().candidates.first?.text, "apple")
        XCTAssertNil(engine.currentState().candidates.first?.gloss)
        engine.type("1")
        XCTAssertEqual(committed(engine.press(.enter)), "apple")
        engine.type("www.a1-B")
        XCTAssertTrue(engine.currentState().isRawMode)
        XCTAssertTrue(engine.currentState().candidates.isEmpty)
        XCTAssertEqual(committed(engine.press(.space)), "www.a1-B")
    }
}
