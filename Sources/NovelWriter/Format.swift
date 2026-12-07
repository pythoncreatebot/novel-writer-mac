import AppKit
import SwiftUI

enum Pref {
    static let fontFamily = "fontFamily", fontSize = "fontSize", lineHeight = "lineHeight"
    static let paragraphSpacing = "paragraphSpacing", indentChars = "indentChars", theme = "theme"
    static let columnWidth = "columnWidth", dailyGoal = "dailyGoal", backupEnabled = "backupEnabled"
    static let typewriter = "typewriter", showInspector = "showInspector", appearance = "appearance"
    static let inspectorTab = "inspectorTab", localBackupPath = "localBackupPath"
    static let spotlight = "spotlight", autoPair = "autoPair"

    static func registerDefaults() {
        UserDefaults.standard.register(defaults: [
            fontFamily: "Songti SC", fontSize: 18.0, lineHeight: 1.8, paragraphSpacing: 10.0, indentChars: 2.0,
            theme: EditorTheme.autoRaw, appearance: AppAppearance.system.rawValue, columnWidth: 760.0,
            dailyGoal: 3000, inspectorTab: 4, backupEnabled: true, typewriter: false, showInspector: true, spotlight: false, autoPair: false,
        ])
    }
}

enum EditorTheme: String, CaseIterable, Identifiable {
    case paper, white, green, night
    var id: String { rawValue }
    var label: String {
        switch self { case .paper: "暖纸"; case .white: "素白"; case .green: "护眼绿"; case .night: "夜间" }
    }
    var background: NSColor {
        switch self {
        case .paper: NSColor(srgbRed: 0.961, green: 0.933, blue: 0.863, alpha: 1)
        case .white: NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
        case .green: NSColor(srgbRed: 0.890, green: 0.929, blue: 0.804, alpha: 1)
        case .night: NSColor(srgbRed: 0.118, green: 0.118, blue: 0.125, alpha: 1)
        }
    }
    var text: NSColor {
        self == .night ? NSColor(srgbRed: 0.82, green: 0.82, blue: 0.80, alpha: 1) : NSColor(srgbRed: 0.17, green: 0.15, blue: 0.13, alpha: 1)
    }
    var isDark: Bool { self == .night }
    static let autoRaw = "auto"
    static func resolve(_ raw: String, dark: Bool) -> EditorTheme {
        raw == autoRaw ? (dark ? .night : .paper) : (EditorTheme(rawValue: raw) ?? .paper)
    }
}

enum AppAppearance: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var label: String { switch self { case .system: "跟随系统"; case .light: "浅色"; case .dark: "深色" } }
    @MainActor static func apply() {
        let a = AppAppearance(rawValue: UserDefaults.standard.string(forKey: Pref.appearance) ?? "") ?? .system
        NSApp.appearance = a == .system ? nil : NSAppearance(named: a == .dark ? .darkAqua : .aqua)
    }
}

struct EditorFormat: Equatable {
    var fontFamily: String, fontSize: Double, lineHeight: Double, paragraphSpacing: Double, indentChars: Double
    var theme: EditorTheme, columnWidth: Double

    var font: NSFont { Self.font(family: fontFamily, size: fontSize) }
    static func font(family: String, size: Double) -> NSFont {
        NSFontManager.shared.font(withFamily: family, traits: [], weight: 5, size: size) ?? NSFont(name: family, size: size) ?? .systemFont(ofSize: size)
    }
    var paragraphStyle: NSParagraphStyle {
        let p = NSMutableParagraphStyle(), f = font
        p.lineSpacing = max(0, (f.ascender - f.descender + f.leading) * (lineHeight - 1))
        p.paragraphSpacing = paragraphSpacing; p.firstLineHeadIndent = fontSize * indentChars; p.lineBreakMode = .byWordWrapping
        return p
    }
    var attributes: [NSAttributedString.Key: Any] { [.font: font, .paragraphStyle: paragraphStyle, .foregroundColor: theme.text] }
}

enum FontChoices {
    static let preferred: [(String, String)] = [
        ("Songti SC", "宋体"), ("STSong", "华文宋体"), ("Kaiti SC", "楷体"), ("STKaiti", "华文楷体"),
        ("STFangsong", "仿宋"), ("PingFang SC", "苹方"), ("Hiragino Sans GB", "冬青黑体"),
        ("LXGW WenKai", "霞鹜文楷"), ("Source Han Serif SC", "思源宋体"), ("Noto Serif CJK SC", "Noto 宋体"),
    ]
    static var available: [(String, String)] {
        let installed = Set(NSFontManager.shared.availableFontFamilies)
        return preferred.filter { installed.contains($0.0) }
    }
    static var allFamilies: [String] { NSFontManager.shared.availableFontFamilies.sorted() }
}

struct FormatControls: View {
    static let panelWidth: CGFloat = 380
    @AppStorage(Pref.fontFamily) private var fontFamily = "Songti SC"
    @AppStorage(Pref.fontSize) private var fontSize = 18.0
    @AppStorage(Pref.lineHeight) private var lineHeight = 1.8
    @AppStorage(Pref.paragraphSpacing) private var paragraphSpacing = 10.0
    @AppStorage(Pref.indentChars) private var indentChars = 2.0
    @AppStorage(Pref.theme) private var theme = EditorTheme.autoRaw
    @AppStorage(Pref.columnWidth) private var columnWidth = 760.0
    @AppStorage(Pref.appearance) private var appearance = AppAppearance.system.rawValue
    @State private var hoveredTheme: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("文字").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
                GridRow {
                    label("字体")
                    Picker("字体", selection: $fontFamily) {
                        ForEach(FontChoices.available, id: \.0) { Text($0.1).tag($0.0) }
                        Divider()
                        ForEach(FontChoices.allFamilies.filter { f in !FontChoices.preferred.contains { $0.0 == f } }, id: \.self) { Text($0).tag($0) }
                    }.labelsHidden().frame(maxWidth: .infinity, alignment: .leading)
                }
                stepperRow("字号", $fontSize, 12...40, 1, "%.0f pt")
                stepperRow("行距", $lineHeight, 1.0...3.0, 0.1, "%.1f 倍")
                stepperRow("段距", $paragraphSpacing, 0...40, 2, "%.0f pt")
                stepperRow("首行缩进", $indentChars, 0...4, 1, "%.0f 字")
                stepperRow("版心宽度", $columnWidth, 480...1400, 40, "%.0f pt")
            }
            Divider()
            Text("颜色").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 12) {
                GridRow(alignment: .top) {
                    label("背景").padding(.top, 6)
                    HStack(spacing: 8) {
                        swatch(raw: EditorTheme.autoRaw, title: "自动", themes: [.paper, .night]).help("自动：浅色外观用暖纸，深色外观用夜间")
                        ForEach(EditorTheme.allCases) { swatch(raw: $0.rawValue, title: $0.label, themes: [$0]) }
                    }
                }
                GridRow {
                    label("外观")
                    Picker("外观", selection: $appearance) { ForEach(AppAppearance.allCases) { Text($0.label).tag($0.rawValue) } }
                        .pickerStyle(.segmented).labelsHidden().fixedSize()
                }
            }
        }.onChange(of: appearance) { _ in AppAppearance.apply() }
    }

    private func label(_ title: String) -> some View { Text(title).lineLimit(1).fixedSize().gridColumnAlignment(.trailing) }

    private func stepperRow(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>, _ step: Double, _ fmt: String) -> some View {
        GridRow {
            label(title)
            HStack(spacing: 6) {
                Text(String(format: fmt, value.wrappedValue)).monospacedDigit().frame(minWidth: 64, alignment: .trailing)
                Stepper(title, value: value, in: range, step: step).labelsHidden()
                Spacer(minLength: 0)
            }
        }
    }

    private func swatch(raw: String, title: String, themes: [EditorTheme]) -> some View {
        let on = theme == raw, hov = hoveredTheme == raw
        return Button {
            withAnimation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion)) { theme = raw }
        } label: {
            VStack(spacing: 4) {
                HStack(spacing: 0) {
                    ForEach(themes) { t in Color(nsColor: t.background).overlay(Text("文").font(.system(size: 12)).foregroundStyle(Color(nsColor: t.text))) }
                }
                .frame(width: 44, height: 30).clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.primary.opacity(0.18), lineWidth: 1))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.accentColor, lineWidth: on ? 2.5 : 0).padding(-3))
                .scaleEffect(hov && !reduceMotion ? 1.05 : 1.0)
                .shadow(color: .black.opacity(hov ? 0.14 : 0), radius: 4, y: 2)
                Text(title).font(.caption).foregroundStyle(on ? Color.primary : Color.secondary).lineLimit(1).fixedSize()
            }.frame(width: 48).contentShape(Rectangle())
        }
        .buttonStyle(SpringPressButtonStyle(scale: 0.95))
        .animation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion), value: on)
        .animation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion), value: hov)
        .onHover { h in hoveredTheme = h ? raw : (hoveredTheme == raw ? nil : hoveredTheme) }
        .accessibilityLabel("背景：\(title)").accessibilityAddTraits(on ? .isSelected : [])
    }
}
