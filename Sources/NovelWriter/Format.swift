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
struct FormatControls: View {
    @AppStorage(Pref.fontFamily) private var fontFamily = "Songti SC"
    @AppStorage(Pref.fontSize) private var fontSize = 18.0
    @AppStorage(Pref.lineHeight) private var lineHeight = 1.8
    @AppStorage(Pref.paragraphSpacing) private var paragraphSpacing = 10.0
    @AppStorage(Pref.indentChars) private var indentChars = 2.0
    @AppStorage(Pref.theme) private var theme = EditorTheme.autoRaw
    @AppStorage(Pref.columnWidth) private var columnWidth = 760.0
    @AppStorage(Pref.appearance) private var appearance = AppAppearance.system.rawValue

    var body: some View {
        Form {
            Picker("字体", selection: $fontFamily) {
                ForEach(FontChoices.available, id: \.0) { item in
                    Text(item.1).tag(item.0)
                }
                Divider()
                ForEach(FontChoices.allFamilies.filter { f in !FontChoices.preferred.contains { $0.0 == f } }, id: \.self) { f in
                    Text(f).tag(f)
                }
            }
            stepperRow("字号", value: $fontSize, range: 12...40, step: 1, format: "%.0f pt")
            stepperRow("行距", value: $lineHeight, range: 1.0...3.0, step: 0.1, format: "%.1f 倍")
            stepperRow("段距", value: $paragraphSpacing, range: 0...40, step: 2, format: "%.0f pt")
            stepperRow("首行缩进", value: $indentChars, range: 0...4, step: 1, format: "%.0f 字")
            stepperRow("版心宽度", value: $columnWidth, range: 480...1400, step: 40, format: "%.0f pt")
            Picker("背景", selection: $theme) {
                Text("自动").tag(EditorTheme.autoRaw)
                ForEach(EditorTheme.allCases) { t in Text(t.label).tag(t.rawValue) }
            }
            .pickerStyle(.segmented)
            .help("自动：浅色外观用暖纸，深色外观用夜间")
            Picker("外观", selection: $appearance) {
                ForEach(AppAppearance.allCases) { a in Text(a.label).tag(a.rawValue) }
            }
            .pickerStyle(.segmented)
        }
        .onChange(of: appearance) { _ in AppAppearance.apply() }
    }

    private func stepperRow(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double, format: String) -> some View {
        Stepper(value: value, in: range, step: step) {
            HStack {
                Text(title)
                Spacer()
                Text(String(format: format, value.wrappedValue)).monospacedDigit().foregroundStyle(.secondary)
            }
        }
    }
}
