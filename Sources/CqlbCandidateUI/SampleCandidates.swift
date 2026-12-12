import CqlbCore

/// Small fixtures from the shipped tables. Running the actual engine keeps
/// paging, emoji insertion and the annotation switches in sync with the IME,
/// without loading the full dictionaries in the standalone settings preview.
package enum SampleCandidates {
    package static func state(config: Config, pinyin: Bool = false, english: Bool = false) -> EngineState {
        let main = [
            ("苹果", "pbgg"), (config.scheme == .cqlb ? "苹果机" : "骗过", "pbgj"),
            ("普遍规律", "pbgl"), ("排版功能", "pbgn"), ("苹果派", "pbgp"),
            ("皮包公司", "pbgs"), ("皮包骨头", "pbgt"), ("蒲公英", "pbgy"), ("平锅", "plgz"),
        ]
        let readings = [
            ("苹果", "ipingguo"), ("平锅", "ipingguo"), ("苹果机", "ipingguoji"),
            ("苹果派", "ipingguopai"), ("骗过", "ipianguo"), ("蒲公英", "ipugongying"),
        ]
        func table(_ rows: [(String, String)]) -> CodeTable {
            CodeTable(name: "sample", entries: rows.map { Entry(text: $0.0, code: $0.1, weight: 1) })
        }

        let completions = [
            ("apple", "苹果"), ("apples", "苹果"), ("appleton", "阿普尔顿"),
            ("appleseed", "苹果籽"), ("applejack", "苹果白兰地"), ("applecart", "苹果车"),
            ("applesauce", "苹果酱"), ("appleknocker", "乡下人"),
        ]
        let resources = EngineResources(
            main: table(main), pinyin: table(readings),
            english: CodeTable(name: "english", entries: completions.enumerated().map { i, pair in
                Entry(text: pair.0, code: pair.0, weight: UInt32(completions.count - i))
            }),
            emoji: EmojiDict(mapping: ["苹果": ["🍎", "🍏"]]),
            englishGlossary: CandidateGlossary(tsv: """
            平锅\tpan
            排版功能\ttypesetting
            普遍规律\tgeneral rule
            皮包公司\tshell company
            皮包骨头\tskin and bones
            苹果\tapple
            苹果机\tMac
            苹果派\tapple pie
            蒲公英\tdandelion
            骗过\tfool
            """),
            chineseGlossary: CandidateGlossary(tsv: completions.sorted { $0.0 < $1.0 }
                .map { "\($0.0)\t\($0.1)" }.joined(separator: "\n"))
        )
        let engine = Engine(resources: resources, config: .from(config))
        let input = english ? "\(config.scheme.englishPrefix)apple" : (pinyin ? "ipingguo" : "pbg")
        for char in input {
            _ = engine.processKey(KeyEvent(char: char))
        }
        return engine.currentState()
    }
}
