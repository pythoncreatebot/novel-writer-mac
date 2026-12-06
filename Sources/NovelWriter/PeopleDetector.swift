import Foundation
import NaturalLanguage

/// 自动识别出的人物候选：名字、出现次数、出现在几章、第一次出场的位置。
struct PersonCandidate: Identifiable, Hashable, Sendable {
    var id: String { name }
    let name: String
    let count: Int
    let chapterCount: Int
    let firstChapterID: UUID
    let firstChapterTitle: String
    let firstRange: NSRange
    let context: String
}

/// 本地识别中文人名，不联网、不用 AI：
/// 1. 常见姓氏（含复姓）后跟 1～2 个字，且多数时候出现在句首、标点后或“和/对/看着”这类词后面；
///    姓名三字还是两字，看“林晚”后面是不是几乎总跟着“晴”。
/// 2. 不管姓什么，句首的“XX说/道/问”（去掉“笑着”“低声”这类修饰）出现两次以上，也算一个称呼。
/// 3. 只出现一两次的不提示；系统中文词库里的常用词（许多、周围）若用法不像人名，也去掉。
/// 每章扫一遍记下统计，章节改了只重扫那一章，再合并到全书，所以 50 万字也很快。
enum PeopleDetector {
    // MARK: 字符分类

    struct F {
        static let surname: UInt16 = 1 << 0
        static let prevOK: UInt16 = 1 << 1
        static let strongFollow: UInt16 = 1 << 2
        static let notGiven: UInt16 = 1 << 3
        static let locative: UInt16 = 1 << 4
        static let follow: UInt16 = 1 << 5
        static let genericBad: UInt16 = 1 << 6
        static let genericBadEnd: UInt16 = 1 << 7
        static let say: UInt16 = 1 << 8
    }

    static let surnames = "王李张刘陈杨黄赵吴周徐孙马朱胡郭何高林罗郑梁谢宋唐许韩冯邓曹彭曾肖田董袁潘于蒋蔡余杜叶程苏魏吕丁任沈姚卢姜崔钟谭陆汪范金石廖贾夏韦付方白邹孟熊秦邱江尹薛闫段雷侯龙史陶黎贺顾毛郝龚邵钱严覃武戴莫孔汤常温康施文牛樊葛邢安齐易乔伍庞颜倪庄聂章鲁岳翟殷詹申欧耿兰焦俞左柳甘祝包宁尚符舒阮柯纪梅童凌毕季裴霍涂苗谷盛曲翁冉骆蓝游辛靳管柴蒙鲍华喻祁蒲房滕屈饶牟艾尤穆卓缪褚娄窦戚岑景宫费卜晏席卫米柏宗瞿桂佟臧闵邬边卞姬仇栾隋刁沙荣巫寇桑郎甄丛仲虞敖巩佘池苑迟邝封楚萧慕燕云花洛墨风秋凤"
    /// “小七”“阿九”这类小名：只取后面一个字
    static let pseudoSurnames = "小阿"
    static let compoundSurnames = "欧阳 司马 上官 慕容 诸葛 东方 南宫 令狐 皇甫 独孤 宇文 长孙 公孙 夏侯 轩辕 端木 百里 司徒 西门 尉迟 纳兰 拓跋 呼延 申屠 闻人 赫连 澹台 钟离"
    /// 名字前面常见的字：“和林晚”“看着林晚”“对沈砚”
    static let prevOKChars = "和与跟对向把被让叫给见是问找等着了喊请拉看望帮替陪随同冲朝将及唤道说有连当令使带送抱扶拦打救杀告诉怕恨爱想像如似若只但而"
    /// 名字后面常见的动作：用来判断常用词（“许多”“周围”）是不是被当成人名用
    static let strongFollowChars = "说道问答喊叫笑骂叹想看望点摇皱站走转回抬低愣怔盯拉推抓握拍接拿递跑跪坐躺哭咬伸心脸眼手身嘴目头眉也却便就又都正已还没终竟才忽突连刚自听知觉似仍早曾会能要可只并"
    static let followChars = "的一不这那此微轻淡怒苦大慢默猛缓冷沉向对把被将从在是和与"
    /// 不会出现在名字里（紧跟在姓后面）的字
    static let notGivenChars = "的了着是在不也都就又却便和与说道问答这那他她它我你您们么吗呢吧啊呀哟哈呵嗯把被给对从向到得地个很太更最已还再才只并而且或让叫过来去有没无之其此所以为于自看想喊笑等里上下中外前后内间时候一"
    /// “林家”“王府”“白色”这种两字组合不是人名
    static let locativeChars = "边里中下前后外内头面旁侧处家府国城山河湖门宫殿楼阁村镇州县色光衣子园树木事情物品体脚手身些种类样式点况气兴朝代"
    static let genericBadChars = "的了着是在不也都就又却便和与说道问答这那他她它我你您们么吗呢吧啊把被给对从向到得地很太更最已还再才只并而且或让叫过有没无之其此所以为于自看想喊等时候听见忽突然后"
    static let genericBadEndChars = "头声眉牙气口着地然来去了过起住下身手眼笑哭喝叹问说答应续释充咕囔息和嘴吟默刻久晌后前时即是也又便却道喊叫骂"
    static let sayChars = "说道问喊叫答"
    /// “林晚晴笑着说”去掉“笑着”
    static let modifierWords = "冷笑 苦笑 轻笑 笑着 轻声 低声 沉声 柔声 大声 冷声 厉声 颤声 哑声 淡淡 冷冷 缓缓 慢慢 轻轻 低低 忽然 突然 开口 接着 继续 连忙 急忙 赶紧 只好 不禁 一边 慌忙 笑 叹 怒 喝 回 又 也 便 却 才 就"
    /// 永远不提示的词：泛称、时间词、常见的“姓氏字开头”的词
    static let stopWords = """
    众人 那人 此人 来人 少年 少女 老者 女子 男子 两人 二人 三人 对方 大家 有人 旁人 这人 老人 孩子 女人 男人 弟子 侍卫 \
    其他 别人 自己 他人 良久 半晌 片刻 许久 随即 然后 最后 终于 于是 当即 立刻 马上 不禁 仍然 依旧 喃喃 沉吟 犹豫 沉默 \
    半天 高兴 方才 方向 方法 方便 白色 黄色 金色 红色 蓝色 白天 黄昏 江湖 常常 文字 明白 安静 安全 钱财 石头 燕子 东方 \
    姑娘 公子 小姐 夫人 大人 少爷 老爷 客官 众位 诸位 各位 二位 三位 几位 那位 这位 白衣 黑衣 青衣 许多 周围 小心 小声 \
    小店 小子 小孩 小路 小小 小人 小半 小东 小畜 小时 胡同 舒服 辛苦 曾经 花白 迟疑 胡闹 封建 安宁 高高 包好 包括 于今 \
    余下 余地 叶片 云层 风声 风雨 风景 花园 花朵 秋天 秋风 冯氏 毕竟 程度 苏醒 陆续 范围 金属 石阶 夏天 温暖 温和 康复 \
    齐声 易于 乔装 庞大 严肃 严厉 武功 武器 戴着 莫非 莫名 孔洞 常年 常见 文章 安排 安心 宁可 尚未 符合 舒适 纪念 \
    梅花 凌晨 毕业 季节 霍然 苗头 谷底 盛开 曲折 骆驼 蓝天 游戏 辛酸 管理 蒙面 华丽 屈服 艾草 尤其 穆然 卓越 景色 宫女 \
    费用 席间 卫兵 米饭 柏油 宗门 桂花 边缘 沙发 荣耀 巫师 桑叶 甄别 仲夏 池水 封锁 楚楚 萧瑟 慕名 燕窝 云雾 洛阳 墨色 \
    凤凰 黄金 白发 高手 高大 高声 江水 江面 林间 林子 张开 张望 张口 李子 杨柳 赵国 吴国 周末 徐徐 孙子 马上 马车 朱红 \
    郭外 何必 何况 何时 何处 何等 罗列 郑重 梁上 谢谢 宋朝 唐朝 许是 韩国 邓氏 彭湃 田野 董事 袁氏 潘氏 蒋氏 蔡氏 \
    杜鹃 叶落 程序 魏国 吕氏 丁点 任何 任由 任凭 沈默 姚氏 卢氏 姜汤 崔嵬 钟声 钟表 谭氏 陆地 汪洋 范例 金子 夏日 贺喜 \
    顾不 顾虑 顾客 毛发 毛病 龙虎 史上 陶瓷 黎明 雷声 雷霆 侯爷 秦国 江南 江北 尹氏 薛氏 段落 万一 熊熊 孟浪 邹氏 白白 \
    方式 方面 方圆 白日 白雪 金光 石门 石桌 文武 安然 常人 温柔 施展 牛肉 葛布 齐齐 易容 乔木 伍长 庞然 颜色 倪氏 庄子 \
    聂氏 章节 鲁莽 岳父 岳母 殷红 申请 欧洲 关键 兰花 焦急 俞氏 左右 左手 柳树 甘心 祝贺 包裹 包袱 尚且 舒展 阮氏 纪律
    """

    private static let compounds: Set<UInt32> = {
        var s = Set<UInt32>()
        for w in compoundSurnames.split(separator: " ") {
            let u = Array(String(w).utf16)
            if u.count == 2 { s.insert(UInt32(u[0]) << 16 | UInt32(u[1])) }
        }
        return s
    }()

    private static let table: [UInt16] = {
        var t = [UInt16](repeating: 0, count: 0x9FFF - 0x4E00 + 1)
        func mark(_ chars: String, _ f: UInt16) {
            for u in chars.utf16 where isHan(u) { t[Int(u) - 0x4E00] |= f }
        }
        mark(surnames + pseudoSurnames, F.surname)
        mark(prevOKChars, F.prevOK)
        mark(strongFollowChars, F.strongFollow)
        mark(followChars, F.follow)
        mark(notGivenChars, F.notGiven)
        mark(locativeChars, F.locative)
        mark(genericBadChars, F.genericBad)
        mark(genericBadEndChars, F.genericBadEnd)
        mark(sayChars, F.say)
        return t
    }()

    private static let modifiers: [[unichar]] = modifierWords.split(separator: " ")
        .map { Array(String($0).utf16) }
        .sorted { $0.count > $1.count }

    static let stopKeys: Set<UInt64> = Set(stopWords.split(whereSeparator: { $0 == " " || $0 == "\n" })
        .compactMap { key(String($0)) })

    private static let xiao: unichar = 0x5C0F  // 小
    private static let a: unichar = 0x963F     // 阿

    @inline(__always) static func isHan(_ u: unichar) -> Bool { u >= 0x4E00 && u <= 0x9FFF }
    @inline(__always) static func has(_ u: unichar, _ f: UInt16) -> Bool {
        isHan(u) && table[Int(u) - 0x4E00] & f != 0
    }

    // MARK: 名字编码：最多 4 个字（UTF-16）塞进一个 UInt64，省掉大量字符串分配

    static func key(_ s: String) -> UInt64? {
        let u = Array(s.utf16)
        guard (1...4).contains(u.count), u.allSatisfy(isHan) else { return nil }
        return u.reduce(UInt64(0)) { $0 << 16 | UInt64($1) }
    }

    @inline(__always) static func key(_ u: UnsafeBufferPointer<unichar>, _ start: Int, _ end: Int) -> UInt64 {
        var k: UInt64 = 0
        for j in start..<end { k = k << 16 | UInt64(u[j]) }
        return k
    }

    static func length(_ k: UInt64) -> Int {
        var n = 0, x = k
        while x != 0 { n += 1; x >>= 16 }
        return n
    }

    static func string(_ k: UInt64) -> String {
        var units: [unichar] = []
        var x = k
        while x != 0 { units.append(unichar(x & 0xFFFF)); x >>= 16 }
        units.reverse()
        return String(utf16CodeUnits: units, count: units.count)
    }

    // MARK: 单章扫描

    struct Tally: Sendable {
        var count: Int32 = 0
        /// 前面是句首、标点或“和/对/看着”
        var good: Int32 = 0
        /// 同时后面跟着“说/笑/看/点头”这类动作
        var strong: Int32 = 0
        /// 第一次出现的位置（UTF-16），合并到全书后不用
        var first: Int32 = -1

        mutating func add(at i: Int, good g: Bool, strong s: Bool) {
            if first < 0 { first = Int32(i) }
            count += 1
            if g { good += 1 }
            if s { strong += 1 }
        }
        mutating func merge(_ o: Tally, sign: Int32) {
            count += sign * o.count
            good += sign * o.good
            strong += sign * o.strong
        }
    }

    struct ChapterScan: Sendable {
        var tallies: [UInt64: Tally] = [:]
        var dialogue: [UInt64: Int32] = [:]
    }

    static func scan(_ text: String) -> ChapterScan { scan(text as NSString) }

    static func scan(_ ns: NSString) -> ChapterScan {
        let n = ns.length
        var out = ChapterScan()
        guard n > 1 else { return out }
        var buf = [unichar](repeating: 0, count: n)
        ns.getCharacters(&buf, range: NSRange(location: 0, length: n))
        buf.withUnsafeBufferPointer { u in
            for i in 0..<n {
                let c = u[i]
                guard isHan(c) else { continue }
                let boundary = i == 0 || !isHan(u[i - 1])
                let prevOK = boundary || has(u[i - 1], F.prevOK)
                if boundary { scanDialogue(u, i, n, &out.dialogue) }

                var sl = 0
                if i + 1 < n, compounds.contains(UInt32(c) << 16 | UInt32(u[i + 1])) { sl = 2 }
                else if has(c, F.surname) { sl = 1 }
                guard sl > 0 else { continue }
                let pseudo = sl == 1 && (c == xiao || c == a)
                for gl in 1...2 {
                    let e = i + sl + gl
                    if e > n { break }
                    let g = u[e - 1]
                    if !isHan(g) { break }
                    if gl == 1 && has(g, F.notGiven) { break }
                    if gl == 2 && (pseudo || has(g, F.notGiven | F.strongFollow | F.follow | F.locative)) { break }
                    if sl == 1 && gl == 1 && has(g, F.locative) { continue }
                    let next: unichar = e < n ? u[e] : 0
                    let strong = prevOK && (next == 0xFF1A || next == 0x3A || has(next, F.strongFollow))
                    out.tallies[key(u, i, e), default: Tally()].add(at: i, good: prevOK, strong: strong)
                }
            }
        }
        return out
    }

    /// 句首的“XX说/道/问”：去掉“笑着”“低声”等修饰后剩 2～4 个字就记一次
    private static func scanDialogue(_ u: UnsafeBufferPointer<unichar>, _ i: Int, _ n: Int, _ out: inout [UInt64: Int32]) {
        var j = i
        while j < n && isHan(u[j]) && j - i < 8 { j += 1 }
        guard j - i >= 3, has(u[j - 1], F.say), j == n || !isHan(u[j]) else { return }
        var end = j - 1
        var changed = true
        while changed {
            changed = false
            for m in modifiers where end - i > m.count {
                var match = true
                for (o, ch) in m.enumerated() where u[end - m.count + o] != ch { match = false; break }
                if match { end -= m.count; changed = true; break }
            }
        }
        let len = end - i
        guard (2...4).contains(len), !has(u[end - 1], F.genericBadEnd) else { return }
        for p in i..<end where has(u[p], F.genericBad) { return }
        out[key(u, i, end), default: 0] += 1
    }

    // MARK: 全书合并与判定

    /// 全书的合计。章节变了就减去旧的、加上新的，不用全书重算。
    struct Totals {
        var tallies: [UInt64: Tally] = [:]
        var dialogue: [UInt64: Int32] = [:]

        mutating func apply(_ s: ChapterScan, sign: Int32) {
            for (k, t) in s.tallies {
                var cur = tallies[k] ?? Tally()
                cur.merge(t, sign: sign)
                if cur.count <= 0 { tallies[k] = nil } else { tallies[k] = cur }
            }
            for (k, h) in s.dialogue {
                let v = (dialogue[k] ?? 0) + sign * h
                dialogue[k] = v > 0 ? v : nil
            }
        }
    }

    /// 系统自带的中文词库（判断“许多”“周围”这类常用词）。没有就只靠规则。
    private static let vocabulary: NLEmbedding? = NLEmbedding.wordEmbedding(for: .simplifiedChinese)
    private static let vocabLock = NSLock()

    static var hasVocabulary: Bool {
        vocabLock.lock(); defer { vocabLock.unlock() }
        return vocabulary != nil
    }

    static func isCommonWord(_ s: String) -> Bool {
        vocabLock.lock(); defer { vocabLock.unlock() }
        return vocabulary?.contains(s) ?? false
    }

    /// 选出像人名的词。返回名字的编码。
    static func accept(_ totals: Totals, isCommonWord: (String) -> Bool = PeopleDetector.isCommonWord) -> [UInt64] {
        var acc = Set<UInt64>()
        for (k, t) in totals.tallies where t.count >= 3 && t.good * 2 >= t.count && t.good >= 2 && !stopKeys.contains(k) {
            acc.insert(k)
        }
        // 三字名和两字名：“林晚”几乎总跟着“晴”时，留“林晚晴”去“林晚”；否则去掉三字的
        let longer = totals.tallies.keys.filter { length($0) >= 3 }.sorted { length($0) < length($1) }
        for k in longer {
            let p = k >> 16
            guard let pt = totals.tallies[p], let t = totals.tallies[k] else { continue }
            if t.count >= 3 && Double(t.count) >= 0.6 * Double(pt.count) && t.good * 3 >= t.count && !stopKeys.contains(k) {
                acc.remove(p)
                acc.insert(k)
            } else {
                acc.remove(k)
            }
        }
        for (k, h) in totals.dialogue where h >= 2 && !stopKeys.contains(k) {
            acc.insert(k)
        }
        // 常用词又很少像人名那样“后面跟动作”的，去掉
        return acc.filter { k in
            if (totals.dialogue[k] ?? 0) >= 2 { return true }
            guard let t = totals.tallies[k] else { return true }
            // 后面常跟动作，或几乎总在句首/标点后出现：像人名，留着
            if t.strong * 3 >= t.count || t.good * 10 >= t.count * 8 { return true }
            return !isCommonWord(string(k))
        }
    }

    // MARK: 一次性识别（测试、小书用）

    static func detect(_ chapters: [ChapterSource], isCommonWord: (String) -> Bool = PeopleDetector.isCommonWord) -> [PersonCandidate] {
        let index = PeopleIndex()
        let list: [PeopleIndex.Chapter] = chapters.map { c in
            (id: c.id, title: c.title, stamp: nil, load: { c.text })
        }
        return index.update(list, isCommonWord: isCommonWord)
    }
}

/// 全书人物识别的缓存：每章的扫描结果按文件修改时间缓存，只重扫改过的章节。
/// 不是线程安全的，只在一个串行队列上用。
final class PeopleIndex: @unchecked Sendable {
    struct Stamp: Equatable {
        let modified: Date?
        let size: Int?
    }
    private struct Entry {
        var stamp: Stamp?
        var text: NSString
        var scan: PeopleDetector.ChapterScan
    }

    private var entries: [UUID: Entry] = [:]
    private var totals = PeopleDetector.Totals()
    /// 最近一次更新重扫了几章（测试用）
    private(set) var lastRescanned = 0

    static func stamp(_ url: URL) -> Stamp {
        // 不用 URL.resourceValues：同一个 URL 对象会缓存旧值
        let a = try? FileManager.default.attributesOfItem(atPath: url.path)
        return Stamp(modified: a?[.modificationDate] as? Date, size: (a?[.size] as? NSNumber)?.intValue)
    }

    typealias Chapter = (id: UUID, title: String, stamp: Stamp?, load: () -> String)

    /// 按书中顺序传入全部章节。stamp 为 nil 表示总是重扫。
    func update(_ chapters: [Chapter], isCommonWord: (String) -> Bool = PeopleDetector.isCommonWord) -> [PersonCandidate] {
        lastRescanned = 0
        let valid = Set(chapters.map { $0.id })
        for (id, e) in entries where !valid.contains(id) {
            totals.apply(e.scan, sign: -1)
            entries[id] = nil
        }
        for ch in chapters {
            if let old = entries[ch.id], let s = ch.stamp, old.stamp == s { continue }
            let text = ch.load() as NSString
            let scan = PeopleDetector.scan(text)
            if let old = entries[ch.id] { totals.apply(old.scan, sign: -1) }
            totals.apply(scan, sign: 1)
            entries[ch.id] = Entry(stamp: ch.stamp, text: text, scan: scan)
            lastRescanned += 1
        }
        return candidates(chapters, isCommonWord: isCommonWord)
    }

    private func candidates(_ chapters: [Chapter], isCommonWord: (String) -> Bool) -> [PersonCandidate] {
        let keys = PeopleDetector.accept(totals, isCommonWord: isCommonWord)
        var out: [PersonCandidate] = []
        for k in keys {
            let name = PeopleDetector.string(k)
            let tallied = totals.tallies[k] != nil
            var count = 0, chapterCount = 0
            var first: (id: UUID, title: String, range: NSRange, text: NSString)?
            for ch in chapters {
                guard let e = entries[ch.id] else { continue }
                var c = 0
                var loc = -1
                if tallied {
                    if let t = e.scan.tallies[k] { c = Int(t.count); loc = Int(t.first) }
                } else {
                    var r = NSRange(location: 0, length: e.text.length)
                    while true {
                        let f = e.text.range(of: name, options: .literal, range: r)
                        if f.location == NSNotFound { break }
                        if loc < 0 { loc = f.location }
                        c += 1
                        r = NSRange(location: f.location + f.length, length: e.text.length - f.location - f.length)
                    }
                }
                guard c > 0 else { continue }
                count += c
                chapterCount += 1
                if first == nil {
                    first = (ch.id, ch.title, NSRange(location: loc, length: (name as NSString).length), e.text)
                }
            }
            guard count >= 3, let f = first else { continue }
            let start = max(0, f.range.location - 14)
            let end = min(f.text.length, f.range.location + f.range.length + 14)
            let ctx = f.text.substring(with: NSRange(location: start, length: end - start))
                .replacingOccurrences(of: "\n", with: " ")
                .trimmingCharacters(in: .whitespaces)
            out.append(PersonCandidate(name: name, count: count, chapterCount: chapterCount,
                                       firstChapterID: f.id, firstChapterTitle: f.title,
                                       firstRange: f.range, context: ctx))
        }
        return out.sorted { $0.count != $1.count ? $0.count > $1.count : $0.name < $1.name }
    }
}
