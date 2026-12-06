import Foundation
import XCTest
@testable import NovelWriter

// 轻量属性测试：确定性随机数 + 生成器 + 按规模缩小反例。
// 不引第三方库（SwiftCheck 已多年不维护，SPM 拉依赖还会拖慢 CI）。
//
// 环境变量：
//   PROPERTY_ITERATIONS  每条性质的随机用例数（默认 200）
//   PROPERTY_SEED        起始种子（默认固定，CI 每次跑同一批用例，失败可稳定重现）

/// SplitMix64：快、分布好、可重现
struct Rng {
    private(set) var state: UInt64
    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    mutating func int(_ r: ClosedRange<Int>) -> Int {
        let span = UInt64(r.upperBound - r.lowerBound) &+ 1
        return r.lowerBound + Int(next() % span)
    }

    mutating func chance(_ p: Double) -> Bool {
        Double(next() >> 11) / Double(UInt64(1) << 53) < p
    }

    mutating func pick<T>(_ a: [T]) -> T { a[int(0...(a.count - 1))] }

    mutating func shuffled<T>(_ a: [T]) -> [T] {
        var a = a
        if a.count < 2 { return a }
        for i in stride(from: a.count - 1, to: 0, by: -1) { a.swapAt(i, int(0...i)) }
        return a
    }
}

enum Prop {
    static var iterations: Int {
        Int(ProcessInfo.processInfo.environment["PROPERTY_ITERATIONS"] ?? "") ?? 200
    }
    static var baseSeed: UInt64 {
        UInt64(ProcessInfo.processInfo.environment["PROPERTY_SEED"] ?? "") ?? 20_261_206
    }

    /// 对随机输入检查性质。body 返回 nil 表示通过，返回字符串表示反例（说明哪里不对）。
    /// 规模 size 从 1 逐渐增大到 maxSize；失败后再在更小的规模里找同样失败的例子，报告最小的那个。
    @discardableResult
    static func forAll(_ name: String, iterations: Int? = nil, maxSize: Int = 30,
                       file: StaticString = #filePath, line: UInt = #line,
                       _ body: (inout Rng, Int) throws -> String?) rethrows -> Bool {
        let n = iterations ?? Self.iterations
        for i in 0..<n {
            let size = 1 + i * maxSize / max(1, n)
            let seed = baseSeed &+ UInt64(i) &* 7919
            var rng = Rng(seed: seed)
            guard let msg = try body(&rng, size) else { continue }
            var best = (seed: seed, size: size, msg: msg)
            search: for s in 1..<max(1, size) {
                for k in 0..<40 {
                    let sd = seed &+ UInt64(k) &* 104_729
                    var r = Rng(seed: sd)
                    if let m = try body(&r, s) { best = (sd, s, m); break search }
                }
            }
            XCTFail("性质「\(name)」找到反例（seed=\(best.seed) size=\(best.size)，第 \(i + 1) 个用例首次失败）：\(best.msg)",
                    file: file, line: line)
            return false
        }
        return true
    }
}

/// 对比两个值，不等时给出可读的说明
func diff<T: Equatable>(_ actual: T, _ expected: T, _ what: String) -> String? {
    actual == expected ? nil : "\(what)：实际 \(String(reflecting: actual))，期望 \(String(reflecting: expected))"
}

/// 中文书稿常见字符的生成器
@MainActor
enum Gen {
    static let han = Array("林远苏晚风雨云城墙月光刀剑茶馆信师父客栈雪夜青石板人大天下山水火心手说道来去看你我他她的了是不在有这那里沈砚台")
    static let punct = Array("，。！？；：、“”‘’…—（）《》·")
    static let ascii = Array("abcXYZ0129 ,.;:!?\"'-#()[]&<>$\\")
    /// 容易出问题的字符：全角空格、制表符、不换行空格、表情（代理对）、组合字符、康熙部首、全角数字、零宽字符、BOM、控制字符
    static let exotic: [Character] = ["\u{3000}", "\t", "\u{00A0}", "😀", "👨‍👩‍👧", "e\u{301}", "⼀", "⼈", "１", "Ⅻ",
                                      "\u{200B}", "\u{FEFF}", "\u{0B}", "\u{0C}", "\u{01}", "\u{FFFF}", "\u{85}"]

    static func char(_ r: inout Rng, exotic p: Double = 0.05) -> Character {
        if r.chance(p) { return r.pick(exotic) }
        switch r.int(0...9) {
        case 0...5: return r.pick(han)
        case 6...7: return r.pick(punct)
        default: return r.pick(ascii)
        }
    }

    static func line(_ r: inout Rng, maxLen: Int, exotic p: Double = 0.05) -> String {
        let n = r.int(0...max(0, maxLen))
        var s = ""
        for _ in 0..<n { s.append(char(&r, exotic: p)) }
        return s
    }

    /// 由给定字符组成的串
    static func string(_ r: inout Rng, from alphabet: [Character], len: ClosedRange<Int>) -> String {
        let n = r.int(len)
        var s = ""
        for _ in 0..<n { s.append(r.pick(alphabet)) }
        return s
    }

    static func text(_ r: inout Rng, lines: Int, maxLen: Int, exotic p: Double = 0.05) -> String {
        let n = r.int(0...max(0, lines))
        var out: [String] = []
        for _ in 0..<n { out.append(line(&r, maxLen: maxLen, exotic: p)) }
        return out.joined(separator: "\n")
    }

    /// 一段“干净”的正文：只有汉字、中文标点和少量英文，不以章名/卷名/数字编号/#/作者 开头，首尾无空白
    static func bodyParagraph(_ r: inout Rng, maxLen: Int = 30) -> String {
        while true {
            var s = string(&r, from: han + han + punct + Array("ab #12"), len: 1...max(1, maxLen))
            s = s.trimmingCharacters(in: .whitespaces)
            guard !s.isEmpty else { continue }
            if Importer.isChapterTitle(s) || Importer.isVolumeTitle(s) { continue }
            if let f = s.first, "第序楔引前尾后终完番外间作正目卷#0123456789".contains(f) { continue }
            return s
        }
    }

    /// “第N章 xxx”，N 的写法随机（中文、阿拉伯、全角）
    static func numberedTitle(_ n: Int, _ r: inout Rng, unit: String = "章") -> String {
        let style = r.pick([BookStore.NumberStyle.chinese, .arabic, .fullWidth])
        let sub = r.chance(0.6) ? " " + string(&r, from: han, len: 1...8) : ""
        return "第" + BookStore.format(n, style) + unit + sub
    }
}

/// 测试用书稿文件夹
enum TempBook {
    static func folder() -> URL {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("NWProp-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    /// 按给定卷章和正文直接建书，返回打开的 BookStore
    @MainActor
    static func store(_ volumes: [(String, [(String, String)])], title: String = "属性测试") throws -> (BookStore, URL) {
        let f = folder()
        let ch = f.appendingPathComponent("chapters", isDirectory: true)
        try FileManager.default.createDirectory(at: ch, withIntermediateDirectories: true)
        var vols: [Volume] = []
        for (vt, chs) in volumes {
            var v = Volume(title: vt)
            for (t, text) in chs {
                let m = ChapterMeta(title: t)
                try Data(text.utf8).write(to: ch.appendingPathComponent(m.id.uuidString + ".txt"))
                v.chapters.append(m)
            }
            vols.append(v)
        }
        try JSONEncoder.app.encode(BookManifest(title: title, volumes: vols)).write(to: f.appendingPathComponent("book.json"))
        return (BookStore(folder: f, defaultTitle: title), f)
    }
}

/// 参考实现与随机书稿
@MainActor
enum Ref {
    /// 不区分大小写的逐字替换（从左到右、不重叠），返回结果和替换次数。只用于小写化后字符数不变的字母表。
    nonisolated static func literalReplace(_ s: String, _ q: String, _ rep: String) -> (String, Int) {
        let low = Array(s.lowercased()), orig = Array(s), b = Array(q.lowercased())
        precondition(low.count == orig.count && !b.isEmpty)
        var out = "", i = 0, n = 0
        while i < low.count {
            if i + b.count <= low.count, Array(low[i..<(i + b.count)]) == b {
                out += rep; i += b.count; n += 1
            } else {
                out.append(orig[i]); i += 1
            }
        }
        return (out, n)
    }

    /// 随机书：卷名“第N卷 …”、章名“第N章 …”（编号写法随机），每章 1~4 段干净正文
    static func book(_ r: inout Rng, _ size: Int, volumeTitles: Bool) -> ExportBook {
        var parts: [ExportBook.Part] = []
        var n = 0
        for v in 0..<r.int(1...3) {
            var chs: [ExportBook.Chapter] = []
            for _ in 0..<r.int(1...max(1, size / 3)) {
                n += 1
                var ps: [String] = []
                for _ in 0..<r.int(1...4) { ps.append(Gen.bodyParagraph(&r)) }
                chs.append(.init(title: Gen.numberedTitle(n, &r), paragraphs: ps))
            }
            parts.append(.init(title: Gen.numberedTitle(v + 1, &r, unit: "卷"), chapters: chs))
        }
        return ExportBook(title: "测试书", parts: parts, includeVolumeTitles: volumeTitles,
                          author: Gen.string(&r, from: Gen.han, len: 1...4))
    }

    /// 导出书 → 期望导入回来的卷章（不导出卷名时全部归入“第一卷”）
    static func expected(_ b: ExportBook) -> [ImportedBook.Volume] {
        let vols = b.parts.map { p in
            ImportedBook.Volume(title: p.title, chapters: p.chapters.map { .init(title: $0.title, text: $0.paragraphs.joined(separator: "\n")) })
        }
        if b.includeVolumeTitles { return vols }
        return [ImportedBook.Volume(title: "第一卷", chapters: vols.flatMap(\.chapters))]
    }

    /// 两组卷章的第一处不同
    static func firstDifference(_ a: [ImportedBook.Volume], _ b: [ImportedBook.Volume]) -> String? {
        if a.count != b.count { return "卷数 \(a.count) ≠ \(b.count)：\(a.map(\.title)) vs \(b.map(\.title))" }
        for (va, vb) in zip(a, b) {
            if va.title != vb.title { return "卷名「\(va.title)」≠「\(vb.title)」" }
            if va.chapters.count != vb.chapters.count {
                return "「\(va.title)」章数 \(va.chapters.count) ≠ \(vb.chapters.count)：\(va.chapters.map(\.title)) vs \(vb.chapters.map(\.title))"
            }
            for (ca, cb) in zip(va.chapters, vb.chapters) where ca != cb {
                return "章「\(ca.title)」/「\(cb.title)」不同：正文「\(ca.text)」vs「\(cb.text)」"
            }
        }
        return nil
    }

    /// 文件夹里所有普通文件的相对路径 → 内容
    nonisolated static func files(in dir: URL, skipping skip: (String) -> Bool = { _ in false }) -> [String: Data] {
        var out: [String: Data] = [:]
        guard let e = FileManager.default.enumerator(atPath: dir.path) else { return out }
        while let rel = e.nextObject() as? String {
            if skip(rel) { continue }
            let u = dir.appendingPathComponent(rel)
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: u.path, isDirectory: &isDir), !isDir.boolValue {
                out[rel] = (try? Data(contentsOf: u)) ?? Data()
            }
        }
        return out
    }
}
