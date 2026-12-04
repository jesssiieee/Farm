import AppKit
import SwiftUI

private func growth(_ tokens: Int) -> Int {
    switch tokens {
    case 0: 0
    case ..<100_000: 1
    case ..<500_000: 2
    case ..<1_000_000: 3
    default: 4
    }
}

enum UsageView: String, CaseIterable, Identifiable {
    case tokens = "토큰"
    case fiveHours = "5시간"
    case week = "주간"

    var id: Self { self }

    var period: LimitPeriod? {
        switch self {
        case .tokens: nil
        case .fiveHours: .fiveHours
        case .week: .week
        }
    }
}

@MainActor
final class FarmModel: ObservableObject {
    @Published var usage: UsageSnapshot?
    @Published var today = Date()
    @Published var calendar = Calendar.current
    @Published var showYear = false
    @Published var selected: Date?
    @Published var metric = UsageView.tokens

    var todayTokens: Int {
        usage?.days[calendar.startOfDay(for: today)] ?? 0
    }
}

private struct FarmView: View {
    @ObservedObject var model: FarmModel

    private var days: [Date] {
        let today = model.calendar.startOfDay(for: model.today)
        let weekday = model.calendar.component(.weekday, from: today)
        let daysSinceMonday = (weekday + 5) % 7
        let weeks = model.showYear ? 52 : 4
        return (0..<(weeks * 7)).compactMap {
            model.calendar.date(byAdding: .day, value: $0 - (weeks - 1) * 7 - daysSinceMonday, to: today)
        }
    }

    private let colors: [Color] = [
        .secondary.opacity(0.15),
        Color(red: 0.62, green: 0.80, blue: 0.44),
        Color(red: 0.38, green: 0.67, blue: 0.28),
        Color(red: 0.22, green: 0.52, blue: 0.24),
        Color(red: 0.09, green: 0.37, blue: 0.17)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("사용량 지표", selection: $model.metric) {
                ForEach(UsageView.allCases) { metric in
                    Text(metric.rawValue).tag(metric)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            if let usage = model.usage, usage.hasReadableSource {
                metricSummary(usage)

                HStack {
                    Text(model.showYear ? "최근 52주 토큰" : "최근 4주 토큰").font(.headline)
                    Spacer()
                    Button(model.showYear ? "4주 보기" : "1년 보기") {
                        model.showYear.toggle()
                        model.selected = nil
                    }
                    .controlSize(.small)
                }

                HStack(alignment: .top, spacing: 6) {
                    VStack(alignment: .trailing, spacing: 3) {
                        ForEach(["월", "화", "수", "목", "금", "토", "일"], id: \.self) { label in
                            Text(label).font(.system(size: 9)).frame(height: 12)
                        }
                    }
                    .foregroundStyle(.secondary)
                    if model.showYear {
                        ScrollViewReader { proxy in
                            ScrollView(.horizontal) { grid(usage) }
                                .onAppear { proxy.scrollTo("latest", anchor: .trailing) }
                        }
                    } else {
                        grid(usage)
                    }
                }

                if let selected = model.selected {
                    Text(dayLabel(selected, usage)).font(.caption)
                } else {
                    HStack(spacing: 4) {
                        Text("적음")
                        ForEach(0..<colors.count, id: \.self) { index in
                            RoundedRectangle(cornerRadius: 2).fill(colors[index]).frame(width: 10, height: 10)
                        }
                        Text("많음")
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("사용량 범례, 0, 10만 미만, 50만 미만, 100만 미만, 100만 이상")
                }
            } else if model.usage == nil {
                ProgressView("사용량을 읽는 중").controlSize(.small)
            } else {
                Text("이 맥에서 Codex 세션 기록을 찾을 수 없어요.")
                    .foregroundStyle(.secondary)
            }
            Divider()
            HStack {
                Spacer()
                Button("Farm 종료") { NSApp.terminate(nil) }.controlSize(.small)
            }
        }
        .padding(16)
        .frame(width: model.showYear ? 440 : 265)
    }

    @ViewBuilder
    private func metricSummary(_ usage: UsageSnapshot) -> some View {
        if let period = model.metric.period {
            Text(model.metric == .fiveHours ? "5시간 한도 사용량" : "주간 한도 사용량")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if let reading = usage.limits[period] {
                if let reset = reading.resetsAt, reset <= model.today {
                    Text("새 사용률 기록 대기 중").font(.callout)
                } else {
                    Text((reading.usedPercent / 100).formatted(.percent.precision(.fractionLength(0...1))))
                        .font(.system(.title, design: .rounded, weight: .semibold))
                        .monospacedDigit()
                    ProgressView(value: min(max(reading.usedPercent, 0), 100), total: 100)
                        .accessibilityLabel("한도 사용량")
                    if let reset = reading.resetsAt {
                        Text("초기화 \(reset.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            } else {
                Text("저장된 사용률 기록이 없어요.").font(.callout)
            }
        } else {
            Text("오늘 사용량").font(.subheadline).foregroundStyle(.secondary)
            Text("\(model.todayTokens.formatted()) 토큰")
                .font(.system(.title, design: .rounded, weight: .semibold))
                .monospacedDigit()
        }
    }

    private func dayLabel(_ day: Date, _ usage: UsageSnapshot) -> String {
        "\(day.formatted(date: .abbreviated, time: .omitted)) · \((usage.days[day] ?? 0).formatted()) 토큰"
    }

    private func grid(_ usage: UsageSnapshot) -> some View {
        LazyHGrid(rows: Array(repeating: GridItem(.fixed(12), spacing: 3), count: 7), spacing: 3) {
            ForEach(days, id: \.self) { day in
                if day <= model.today {
                    Button { model.selected = day } label: {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(colors[growth(usage.days[day] ?? 0)])
                            .overlay {
                                if model.selected == day || model.calendar.isDate(day, inSameDayAs: model.today) {
                                    RoundedRectangle(cornerRadius: 2).strokeBorder(Color.primary.opacity(0.55))
                                }
                            }
                            .frame(width: 12, height: 12)
                    }
                    .buttonStyle(.plain)
                    .help(dayLabel(day, usage))
                    .accessibilityLabel(dayLabel(day, usage))
                } else {
                    Color.clear.frame(width: 12, height: 12).accessibilityHidden(true)
                }
            }
            Color.clear.frame(width: 1, height: 12).id("latest").accessibilityHidden(true)
        }
    }
}

@MainActor
final class FarmController: NSObject, NSApplicationDelegate {
    private let model = FarmModel()
    private let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let popover = NSPopover()
    private var refreshTask: Task<Void, Never>?
    private var animation: Task<Void, Never>?

    func applicationDidFinishLaunching(_ notification: Notification) {
        popover.behavior = .transient
        popover.contentViewController = NSHostingController(rootView: FarmView(model: model))
        status.button?.target = self
        status.button?.action = #selector(togglePopover)
        drawIcon()

        let reader = UsageReader(root: UsageReader.localRoot)

        refreshTask = Task {
            while !Task.isCancelled {
                let calendar = Calendar.current
                let next = await reader.snapshot(calendar: calendar)
                let previous = model.usage?.latest
                model.calendar = calendar
                model.today = Date()
                model.usage = next
                if let previous, let latest = next.latest, latest > previous {
                    animate()
                } else if animation == nil {
                    drawIcon()
                }
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }

    @objc private func togglePopover() {
        guard let button = status.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
    }

    private func animate() {
        animation?.cancel()
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            animation = nil
            drawIcon()
            return
        }
        animation = Task {
            for scale in [0.25, 0.45, 0.7, 0.9, 1.0, 0.8, 0.55, 0.25] {
                guard !Task.isCancelled else { return }
                drawIcon(extraLeaf: scale)
                try? await Task.sleep(for: .milliseconds(75))
            }
            guard !Task.isCancelled else { return }
            animation = nil
            drawIcon()
        }
    }

    private func drawIcon(extraLeaf: Double = 0) {
        let level = growth(model.todayTokens)
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            NSColor.black.setFill()
            NSColor.black.setStroke()
            func leaf(x: Double, y: Double, dx: Double, dy: Double) {
                let path = NSBezierPath()
                path.move(to: NSPoint(x: x, y: y))
                path.curve(to: NSPoint(x: x + dx, y: y + dy),
                           controlPoint1: NSPoint(x: x + dx * 0.25, y: y + dy),
                           controlPoint2: NSPoint(x: x + dx * 0.75, y: y + dy * 1.15))
                path.curve(to: NSPoint(x: x, y: y),
                           controlPoint1: NSPoint(x: x + dx * 1.05, y: y + dy * 0.35),
                           controlPoint2: NSPoint(x: x + dx * 0.45, y: y + dy * 0.15))
                path.close()
                path.fill()
            }

            if level == 0 {
                leaf(x: 6, y: 6, dx: 6, dy: 6)
            } else {
                let stem = NSBezierPath()
                stem.move(to: NSPoint(x: 9, y: 3))
                stem.line(to: NSPoint(x: 9, y: 9 + level))
                stem.lineWidth = 1.25
                stem.lineCapStyle = .round
                stem.stroke()
                leaf(x: 9, y: 6, dx: -5, dy: 5)
                if level >= 2 { leaf(x: 9, y: 9, dx: 5, dy: 5) }
                if level >= 3 { leaf(x: 6, y: 3, dx: -4, dy: 4) }
                if level >= 4 { leaf(x: 12, y: 3, dx: 4, dy: 4) }
            }
            if extraLeaf > 0 {
                leaf(x: 9, y: 10, dx: -5 * extraLeaf, dy: 7 * extraLeaf)
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Farm"
        status.button?.image = image
        status.button?.toolTip = "Farm · 오늘 \(model.todayTokens.formatted()) 토큰"
    }
}

@main
struct Farm {
    @MainActor static func main() async {
        let reportLimits = CommandLine.arguments.contains("--report-limits")
        if reportLimits || CommandLine.arguments.contains("--report") {
            let calendar = Calendar.current
            let result = await UsageReader(root: UsageReader.localRoot)
                .snapshot(calendar: calendar)
            if reportLimits {
                for period in LimitPeriod.allCases {
                    if let reading = result.limits[period] {
                        print("\(period.rawValue)\t\(reading.usedPercent)")
                    }
                }
            } else {
                for day in result.days.keys.sorted() {
                    print("\(day.formatted(date: .numeric, time: .omitted))\t\(result.days[day, default: 0])")
                }
            }
            return
        }

        let app = NSApplication.shared
        let controller = FarmController()
        app.setActivationPolicy(.accessory)
        app.delegate = controller
        withExtendedLifetime(controller) { app.run() }
    }
}
