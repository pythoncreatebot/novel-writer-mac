import AppKit
import Combine
import SwiftUI

/// 浮光界面的尺寸：资料栏浮在纸上，四周留一圈纸边
enum FloatingLayout {
    static let inspectorWidth: CGFloat = 316
    static let gap: CGFloat = 10
    static let panelRadius: CGFloat = 18
}

extension View {
    /// 浮在纸上的面板：macOS 26 是 Liquid Glass，macOS 13–15 是普通毛玻璃加细边和阴影。
    /// 面板里的列表、滚动区不画自己的底色，让纸色透上来。
    func floatingPanel(cornerRadius: CGFloat = FloatingLayout.panelRadius) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        return self
            .scrollContentBackground(.hidden)
            .clipShape(shape)
            .adaptiveGlass(in: shape)
    }
}

/// 侧栏底部的今日目标卡：进度环 + 今日字数 + 还差多少 + 连续天数。点开改每日目标。
/// 只订阅今日字数（不订阅整个 StatsStore，打字时本章字数变化不会让它重画）。
struct TodayGoalCard: View {
    let stats: StatsStore
    @AppStorage(Pref.dailyGoal) private var goal = 3000
    @State private var editing = false
    @State private var today = 0
    @State private var streak = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private func note(today: Int, target: Int, reached: Bool) -> String {
        let streakText: String = streak > (reached ? 1 : 0) ? " · 连续 \(streak) 天" : ""
        if reached { return "已达成" + streakText }
        return "还差 \((target - today).formatted()) 字" + streakText
    }

    var body: some View {
        let today = max(0, self.today), target = max(1, goal)
        let progress = min(1, Double(today) / Double(target)), reached = today >= target
        let tint: Color = reached ? .green : .accentColor
        Button { editing.toggle() } label: {
            HStack(spacing: 12) {
                ZStack {
                    Circle().stroke(Color.primary.opacity(0.09), lineWidth: 5)
                    Circle().trim(from: 0, to: progress)
                        .stroke(tint, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    if reached {
                        Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)).foregroundStyle(tint)
                    } else {
                        Text("\(Int(progress * 100))%").font(.system(size: 10, weight: .semibold).monospacedDigit())
                    }
                }
                .frame(width: 42, height: 42)
                VStack(alignment: .leading, spacing: 2) {
                    Text("今日目标").font(.caption).foregroundStyle(.secondary)
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(today.formatted()).font(.title3.weight(.semibold).monospacedDigit()).contentTransition(.numericText())
                        Text("/ \(goal.formatted()) 字").font(.caption).foregroundStyle(.secondary)
                    }
                    Text(note(today: today, target: target, reached: reached))
                        .font(.caption2).foregroundStyle(reached ? Color.green : Color.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.8))
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .help("今日已写 \(today) 字，目标 \(goal) 字。点击修改每日目标")
        .accessibilityLabel("今日目标，已写 \(today) 字，目标 \(goal) 字")
        .animation(Motion.resolve(Motion.smooth, reduceMotion: reduceMotion), value: progress)
        .onReceive(stats.$today.removeDuplicates()) { n in
            if (n > 0) != (self.today > 0) || streak == 0 { streak = stats.streakDays() }
            self.today = n
        }
        .popover(isPresented: $editing, arrowEdge: .trailing) {
            VStack(alignment: .leading, spacing: 10) {
                Text("每日目标").font(.headline)
                Stepper(value: $goal, in: 500...30000, step: 500) { Text("\(goal.formatted()) 字").monospacedDigit() }
                Text("字数按不计空格、计标点的网文口径统计。").font(.caption).foregroundStyle(.secondary)
            }.padding(14).frame(width: 240)
        }
    }
}

/// 纸铺满整窗后，窗口标题、浮动侧栏和资料栏都直接压在纸上：
/// 手动选了夜间纸就让整窗走深色，选了浅色纸就走浅色，免得浅色界面配黑纸时标题看不见。
/// 纸色选“自动”时不干预，跟随系统和应用的外观设置。
struct WindowAppearanceMatcher: NSViewRepresentable {
    let dark: Bool?
    final class Probe: NSView {
        var dark: Bool? { didSet { apply() } }
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); apply() }
        /// 改的是整个应用的外观（本应用只有一个主窗口）：只改窗口外观时，macOS 26 工具栏玻璃不跟着变
        func apply() {
            guard window != nil else { return }
            if let dark {
                let want = NSAppearance(named: dark ? .darkAqua : .aqua)
                if NSApp.appearance?.name != want?.name { NSApp.appearance = want }
            } else {
                AppAppearance.apply()
            }
        }
    }
    func makeNSView(context: Context) -> Probe { let p = Probe(); p.dark = dark; return p }
    func updateNSView(_ p: Probe, context: Context) { if p.dark != dark { p.dark = dark } }
}
