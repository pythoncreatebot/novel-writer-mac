import AppKit
import SwiftUI

/// 排版设置的 UserDefaults 键与默认值
enum Pref {
    static let fontFamily = "fontFamily"
    static let fontSize = "fontSize"
    static let lineHeight = "lineHeight"
    static let paragraphSpacing = "paragraphSpacing"
    static let indentChars = "indentChars"
    static let theme = "theme"
    static let columnWidth = "columnWidth"
    static let dailyGoal = "dailyGoal"
    static let backupEnabled = "backupEnabled"
    static let typewriter = "typewriter"
    static let showInspector = "showInspector"
    static let appearance = "appearance"
    /// 资料栏当前页：0 设定库、1 大纲、2 统计
    static let inspectorTab = "inspectorTab"
    /// 可选本地/外置磁盘备份目录
    static let localBackupPath = "localBackupPath"
    /// 段落聚光灯（专注模式下淡化非当前段）
    static let spotlight = "spotlight"
    /// 中文引号/括号自动成对补全
    static let autoPair = "autoPair"

    static func registerDefaults() {
        UserDefaults.standard.register(defaults: [
            fontFamily: "Songti SC",
            fontSize: 18.0,
            lineHeight: 1.8,
            paragraphSpacing: 10.0,
            indentChars: 2.0,
            theme: EditorTheme.autoRaw,
            appearance: AppAppearance.system.rawValue,
            columnWidth: 760.0,
            dailyGoal: 3000,
            backupEnabled: true,
            typewriter: false,
            showInspector: true,
            spotlight: false,
            autoPair: false,
        ])
    }
}

enum EditorTheme: String, CaseIterable, Identifiable {
    case paper, white, green, night
    var id: String { rawValue }
    var label: String {
        switch self {
        case .paper: return "暖纸"
        case .white: return "素白"
        case .green: return "护眼绿"
        case .night: return "夜间"
        }
    }
    var background: NSColor {
        switch self {
        case .paper: return NSColor(srgbRed: 0.961, green: 0.933, blue: 0.863, alpha: 1)
        case .white: return NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
        case .green: return NSColor(srgbRed: 0.890, green: 0.929, blue: 0.804, alpha: 1)
        case .night: return NSColor(srgbRed: 0.118, green: 0.118, blue: 0.125, alpha: 1)
        }
    }
    var text: NSColor {
        switch self {
        case .night: return NSColor(srgbRed: 0.82, green: 0.82, blue: 0.80, alpha: 1)
        default: return NSColor(srgbRed: 0.17, green: 0.15, blue: 0.13, alpha: 1)
        }
    }
    var isDark: Bool { self == .night }

    /// “自动”：浅色外观用暖纸，深色外观用夜间
    static let autoRaw = "auto"
    static func resolve(_ raw: String, dark: Bool) -> EditorTheme {
        raw == autoRaw ? (dark ? .night : .paper) : (EditorTheme(rawValue: raw) ?? .paper)
    }
}

/// 整个应用的外观（侧栏、资料栏、弹窗）
enum AppAppearance: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var label: String {
        switch self {
        case .system: return "跟随系统"
        case .light: return "浅色"
        case .dark: return "深色"
        }
    }

    @MainActor
    static func apply() {
        let raw = UserDefaults.standard.string(forKey: Pref.appearance) ?? AppAppearance.system.rawValue
        switch AppAppearance(rawValue: raw) ?? .system {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }
}

/// 编辑器排版（值类型，便于比较是否需要重新应用）
struct EditorFormat: Equatable {
    var fontFamily: String
    var fontSize: Double
    var lineHeight: Double
    var paragraphSpacing: Double
    var indentChars: Double
    var theme: EditorTheme
    var columnWidth: Double

    var font: NSFont { Self.font(family: fontFamily, size: fontSize) }

    static func font(family: String, size: Double) -> NSFont {
        NSFontManager.shared.font(withFamily: family, traits: [], weight: 5, size: size)
            ?? NSFont(name: family, size: size)
            ?? NSFont.systemFont(ofSize: size)
    }

    var paragraphStyle: NSParagraphStyle {
        let p = NSMutableParagraphStyle()
        // 用行间距而不是行高倍数：多出的空白放在行下方，光标不会被拉得很高
        let f = font
        let natural = f.ascender - f.descender + f.leading
        p.lineSpacing = max(0, natural * (lineHeight - 1))
        p.paragraphSpacing = paragraphSpacing
        p.firstLineHeadIndent = fontSize * indentChars
        p.lineBreakMode = .byWordWrapping
        return p
    }

    var attributes: [NSAttributedString.Key: Any] {
        [.font: font, .paragraphStyle: paragraphStyle, .foregroundColor: theme.text]
    }
}

/// 常用中文字体（仅显示本机已安装的）
enum FontChoices {
    static let preferred: [(String, String)] = [
        ("Songti SC", "宋体"),
        ("STSong", "华文宋体"),
        ("Kaiti SC", "楷体"),
        ("STKaiti", "华文楷体"),
        ("STFangsong", "仿宋"),
        ("PingFang SC", "苹方"),
        ("Hiragino Sans GB", "冬青黑体"),
        ("LXGW WenKai", "霞鹜文楷"),
        ("Source Han Serif SC", "思源宋体"),
        ("Noto Serif CJK SC", "Noto 宋体"),
    ]

    static var available: [(String, String)] {
        let installed = Set(NSFontManager.shared.availableFontFamilies)
        return preferred.filter { installed.contains($0.0) }
    }

    static var allFamilies: [String] { NSFontManager.shared.availableFontFamilies.sorted() }
}

/// 排版面板（设置窗口和工具栏弹窗共用）
/// 用 Grid 自己排两列：左边中文名称右对齐，右边控件左对齐。
/// 不用 Form：Form 在弹窗里会把 Stepper 的标签挤掉，分段控件也会被截断。
struct FormatControls: View {
    /// 弹窗宽度。五个背景色块 + 标签列刚好放下，自检会核对内容不超出
    static let panelWidth: CGFloat = 380

    @AppStorage(Pref.fontFamily) private var fontFamily = "Songti SC"
    @AppStorage(Pref.fontSize) private var fontSize = 18.0
    @AppStorage(Pref.lineHeight) private var lineHeight = 1.8
    @AppStorage(Pref.paragraphSpacing) private var paragraphSpacing = 10.0
    @AppStorage(Pref.indentChars) private var indentChars = 2.0
    @AppStorage(Pref.theme) private var theme = EditorTheme.autoRaw
    @AppStorage(Pref.columnWidth) private var columnWidth = 760.0
    @AppStorage(Pref.appearance) private var appearance = AppAppearance.system.rawValue

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            section("文字")
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
                GridRow {
                    label("字体")
                    Picker("字体", selection: $fontFamily) {
                        ForEach(FontChoices.available, id: \.0) { item in
                            Text(item.1).tag(item.0)
                        }
                        Divider()
                        ForEach(FontChoices.allFamilies.filter { f in !FontChoices.preferred.contains { $0.0 == f } }, id: \.self) { f in
                            Text(f).tag(f)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                stepperRow("字号", value: $fontSize, range: 12...40, step: 1, format: "%.0f pt")
                stepperRow("行距", value: $lineHeight, range: 1.0...3.0, step: 0.1, format: "%.1f 倍")
                stepperRow("段距", value: $paragraphSpacing, range: 0...40, step: 2, format: "%.0f pt")
                stepperRow("首行缩进", value: $indentChars, range: 0...4, step: 1, format: "%.0f 字")
                stepperRow("版心宽度", value: $columnWidth, range: 480...1400, step: 40, format: "%.0f pt")
            }

            Divider()
            section("颜色")
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 12) {
                GridRow(alignment: .top) {
                    label("背景").padding(.top, 6)
                    HStack(spacing: 8) {
                        swatch(raw: EditorTheme.autoRaw, title: "自动", themes: [.paper, .night])
                            .help("自动：浅色外观用暖纸，深色外观用夜间")
                        ForEach(EditorTheme.allCases) { t in
                            swatch(raw: t.rawValue, title: t.label, themes: [t])
                        }
                    }
                }
                GridRow {
                    label("外观")
                    Picker("外观", selection: $appearance) {
                        ForEach(AppAppearance.allCases) { a in Text(a.label).tag(a.rawValue) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                }
            }
        }
        .onChange(of: appearance) { _ in AppAppearance.apply() }
    }

    private func section(_ title: String) -> some View {
        Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
    }

    private func label(_ title: String) -> some View {
        Text(title)
            .lineLimit(1)
            .fixedSize()
            .gridColumnAlignment(.trailing)
    }

    private func stepperRow(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double, format: String) -> some View {
        GridRow {
            label(title)
            HStack(spacing: 6) {
                Text(String(format: format, value.wrappedValue))
                    .monospacedDigit()
                    .frame(minWidth: 64, alignment: .trailing)
                Stepper(title, value: value, in: range, step: step).labelsHidden()
                Spacer(minLength: 0)
            }
        }
    }

    /// 背景色块：圆角方块显示真实颜色，下面写名称；选中的加强调色描边
    private func swatch(raw: String, title: String, themes: [EditorTheme]) -> some View {
        let selected = theme == raw
        return Button { theme = raw } label: {
            VStack(spacing: 4) {
                HStack(spacing: 0) {
                    ForEach(themes) { t in
                        Color(nsColor: t.background)
                            .overlay(Text("文").font(.system(size: 12)).foregroundStyle(Color(nsColor: t.text)))
                    }
                }
                .frame(width: 44, height: 30)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.primary.opacity(0.18), lineWidth: 1))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.accentColor, lineWidth: selected ? 2.5 : 0).padding(-3))
                Text(title)
                    .font(.caption)
                    .foregroundStyle(selected ? Color.primary : Color.secondary)
                    .lineLimit(1)
                    .fixedSize()
            }
            .frame(width: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("背景：\(title)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
