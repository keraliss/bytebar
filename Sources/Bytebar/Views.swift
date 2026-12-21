import AppKit
import SwiftUI

// The Command Line Tools ship without SwiftUI's macro plugin, so `@State` does not compile.
// Local view state lives in small ObservableObjects held by `@StateObject` instead.

enum Theme {
    static let bgTop = Color(hex: 0x1B1245)
    static let bgBottom = Color(hex: 0x090C22)
    static let down = Color(hex: 0x22D3EE)
    static let up = Color(hex: 0xFF4D9D)
    static let violet = Color(hex: 0x8B5CF6)
    static let accent = LinearGradient(colors: [violet, up], startPoint: .leading, endPoint: .trailing)
    static let palette: [Color] = [0xFF4D9D, 0x8B5CF6, 0x22D3EE, 0xFBBF24, 0x34D399, 0xF97316, 0x60A5FA, 0xE879F9]
        .map { Color(hex: $0) }
    static func color(rank: Int) -> Color { palette[rank % palette.count] }
    static let spring = Animation.spring(response: 0.5, dampingFraction: 0.82)
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}

final class Flag: ObservableObject {
    @Published var on: Bool
    init(_ on: Bool = false) { self.on = on }
}

typealias AppEntry = (key: String, value: Usage)

struct UsageView: View {
    @ObservedObject var store: Store
    @ObservedObject var updater: Updater
    @Namespace private var ns
    /// Bars and the ring grow from zero each time the popover opens.
    @StateObject private var grown = Flag(true)

    var body: some View {
        let apps = store.usage(store.period).sorted { $0.value.total > $1.value.total }
        let rx = apps.reduce(UInt64(0)) { $0 + $1.value.rx }
        let tx = apps.reduce(UInt64(0)) { $0 + $1.value.tx }

        VStack(spacing: 14) {
            HStack(spacing: 10) {
                Logo()
                Text("Bytebar").font(.system(size: 15, weight: .bold, design: .rounded))
                Spacer()
                LiveBadge(active: store.rate.total > 0)
            }

            PeriodPicker(selection: store.period, ns: ns) { p in
                withAnimation(Theme.spring) { store.period = p }
            }

            HeroCard(apps: apps, rx: rx, tx: tx, caption: caption, grown: grown.on)
            LiveCard(history: store.history, rate: store.rate)

            VStack(spacing: 8) {
                HStack {
                    Text("APPS").font(.system(size: 10, weight: .bold)).tracking(1.2)
                    Spacer()
                    Text("\(apps.count)").font(.system(size: 10, weight: .semibold, design: .rounded))
                        .contentTransition(.numericText())
                }
                .foregroundStyle(.white.opacity(0.45))
                .padding(.horizontal, 4)

                if apps.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "antenna.radiowaves.left.and.right")
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(Theme.accent)
                        Text("Waiting for traffic…").font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.white.opacity(0.55))
                    }
                    .frame(maxWidth: .infinity, minHeight: 110)
                    .card()
                } else {
                    AppList(apps: apps, paths: store.file.appPaths, total: rx + tx, grown: grown.on)
                }
            }

            UpdateBar(updater: updater)

            HStack {
                Label("Tracking since \(store.file.sessionStart.formatted(date: .omitted, time: .shortened))",
                      systemImage: "clock")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.45))
                Spacer()
                Button { NSApp.terminate(nil) } label: {
                    Text("Quit").font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 12).padding(.vertical, 5)
                        .background(Capsule().fill(.white.opacity(0.08)))
                        .overlay(Capsule().strokeBorder(.white.opacity(0.12)))
                }
                .buttonStyle(.plain)
                .keyboardShortcut("q")
            }
        }
        .padding(16)
        .frame(width: 360)
        .foregroundStyle(.white)
        .background(Backdrop())
        .environment(\.colorScheme, .dark)
        .onAppear { withAnimation(.easeOut(duration: 0.9)) { grown.on = true } }
        .onDisappear { grown.on = false }
    }

    private var caption: String {
        switch store.period {
        case .session: return "THIS SESSION"
        case .today: return "USED TODAY"
        case .month: return "USED IN \(Date().formatted(.dateTime.month(.wide)).uppercased())"
        }
    }
}

// MARK: - Background

struct Backdrop: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 24)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            ZStack {
                LinearGradient(colors: [Theme.bgTop, Theme.bgBottom], startPoint: .top, endPoint: .bottom)
                glow(Theme.up, 0.30, x: 120 + 35 * cos(t / 5), y: -260 + 30 * sin(t / 4))
                glow(Theme.violet, 0.34, x: -130 + 30 * sin(t / 6), y: -60 + 45 * cos(t / 5))
                glow(Theme.down, 0.20, x: 110 + 25 * sin(t / 7), y: 250 + 35 * cos(t / 6))
            }
            .drawingGroup()
        }
    }

    private func glow(_ c: Color, _ opacity: Double, x: Double, y: Double) -> some View {
        Circle().fill(c.opacity(opacity)).frame(width: 260, height: 260).blur(radius: 70).offset(x: x, y: y)
    }
}

extension View {
    func card(radius: CGFloat = 16) -> some View {
        background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(.white.opacity(0.06)))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(
                LinearGradient(colors: [.white.opacity(0.18), .white.opacity(0.03)],
                               startPoint: .top, endPoint: .bottom), lineWidth: 1))
    }
}

// MARK: - Header

struct Logo: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(LinearGradient(colors: [Color(hex: 0x3B82F6), Theme.violet],
                                 startPoint: .topLeading, endPoint: .bottomTrailing))
            .frame(width: 28, height: 28)
            .overlay(Image(systemName: "arrow.up.arrow.down").font(.system(size: 13, weight: .heavy)))
            .shadow(color: Theme.violet.opacity(0.6), radius: 8, y: 2)
    }
}

struct LiveBadge: View {
    let active: Bool
    @StateObject private var pulse = Flag()

    var body: some View {
        let color = active ? Color(hex: 0x34D399) : .white.opacity(0.35)
        HStack(spacing: 6) {
            ZStack {
                Circle().fill(color.opacity(0.5)).frame(width: 7, height: 7)
                    .scaleEffect(pulse.on && active ? 2.4 : 1).opacity(pulse.on && active ? 0 : 1)
                Circle().fill(color).frame(width: 7, height: 7)
            }
            Text(active ? "LIVE" : "IDLE").font(.system(size: 10, weight: .bold)).tracking(1)
                .foregroundStyle(color)
        }
        .padding(.horizontal, 9).padding(.vertical, 4)
        .background(Capsule().fill(color.opacity(0.12)))
        .onAppear {
            withAnimation(.easeOut(duration: 1.4).repeatForever(autoreverses: false)) { pulse.on = true }
        }
    }
}

struct PeriodPicker: View {
    let selection: Period
    let ns: Namespace.ID
    let select: (Period) -> Void

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Period.allCases) { p in
                Text(p.rawValue)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(p == selection ? 1 : 0.55))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background {
                        if p == selection {
                            Capsule().fill(Theme.accent)
                                .shadow(color: Theme.up.opacity(0.45), radius: 8, y: 2)
                                .matchedGeometryEffect(id: "pill", in: ns)
                        }
                    }
                    .contentShape(Capsule())
                    .onTapGesture { select(p) }
            }
        }
        .padding(4)
        .background(Capsule().fill(.white.opacity(0.07)))
    }
}

// MARK: - Totals

struct HeroCard: View {
    let apps: [AppEntry]
    let rx: UInt64
    let tx: UInt64
    let caption: String
    let grown: Bool

    var body: some View {
        let total = rx + tx
        let (number, unit) = splitBytes(total)
        VStack(alignment: .leading, spacing: 10) {
            Text(caption).font(.system(size: 10, weight: .bold)).tracking(1.2)
                .foregroundStyle(.white.opacity(0.45))
            HStack(spacing: 16) {
                ZStack {
                    Ring(segments: segments(total), grown: grown)
                    VStack(spacing: -2) {
                        Text(number).font(.system(size: 22, weight: .bold, design: .rounded))
                            .contentTransition(.numericText())
                        Text(unit).font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.55))
                    }
                    .minimumScaleFactor(0.6)
                    .frame(width: 66)
                }
                .frame(width: 100, height: 100)

                VStack(spacing: 10) {
                    StatTile(title: "Download", value: rx, symbol: "arrow.down", color: Theme.down)
                    StatTile(title: "Upload", value: tx, symbol: "arrow.up", color: Theme.up)
                    SplitBar(rx: rx, tx: tx, grown: grown)
                }
            }
        }
        .padding(14)
        .card()
    }

    /// The top five apps plus everything else, as (id, color, start, end) fractions of the ring.
    private func segments(_ total: UInt64) -> [(String, Color, Double, Double)] {
        guard total > 0 else { return [] }
        var out: [(String, Color, Double, Double)] = []
        var start = 0.0
        for (i, app) in apps.prefix(5).enumerated() {
            let end = start + Double(app.value.total) / Double(total)
            out.append((app.key, Theme.color(rank: i), start, end))
            start = end
        }
        if start < 0.999 { out.append(("·other", .white.opacity(0.25), start, 1)) }
        return out
    }
}

struct Ring: View {
    let segments: [(String, Color, Double, Double)]
    let grown: Bool

    var body: some View {
        let k = grown ? 1.0 : 0.0
        ZStack {
            Circle().stroke(.white.opacity(0.07), lineWidth: 12)
            ForEach(segments, id: \.0) { _, color, start, end in
                // A small gap between segments; tiny segments get none so they don't vanish.
                let gap = end - start > 0.02 ? 0.006 : 0
                Circle()
                    .trim(from: start * k, to: max(start, end - gap) * k)
                    .stroke(color, style: StrokeStyle(lineWidth: 12, lineCap: .butt))
                    .shadow(color: color.opacity(0.5), radius: 4)
            }
        }
        .rotationEffect(.degrees(-90))
        .padding(6)
    }
}

struct StatTile: View {
    let title: String
    let value: UInt64
    let symbol: String
    let color: Color

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 12, weight: .heavy)).foregroundStyle(color)
                .frame(width: 28, height: 28)
                .background(Circle().fill(color.opacity(0.16)))
            VStack(alignment: .leading, spacing: 1) {
                Text(title.uppercased()).font(.system(size: 9.5, weight: .bold)).tracking(0.8)
                    .foregroundStyle(.white.opacity(0.5))
                Text(formatBytes(value)).font(.system(size: 15, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }
            Spacer(minLength: 0)
        }
    }
}

struct SplitBar: View {
    let rx: UInt64
    let tx: UInt64
    let grown: Bool

    var body: some View {
        let total = Double(rx + tx)
        let down = total > 0 ? Double(rx) / total : 0
        GeometryReader { g in
            HStack(spacing: 2) {
                Capsule().fill(Theme.down).frame(width: max(0, g.size.width * down - 1))
                Capsule().fill(Theme.up)
            }
            .opacity(total > 0 ? 1 : 0.15)
            .scaleEffect(x: grown ? 1 : 0, anchor: .leading)
        }
        .frame(height: 5)
    }
}

// MARK: - Live graph

struct LiveCard: View {
    let history: [Double]
    let rate: Usage

    var body: some View {
        let peak = max(history.max() ?? 0, 1024) * 1.15
        let points = AnimatableVector(values: history.map { $0 / peak })
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Text("SPEED").font(.system(size: 10, weight: .bold)).tracking(1.2)
                    .foregroundStyle(.white.opacity(0.45))
                Spacer()
                rateLabel("arrow.down", rate.rx, Theme.down)
                rateLabel("arrow.up", rate.tx, Theme.up)
            }
            ZStack {
                Sparkline(points: points, closed: true)
                    .fill(LinearGradient(colors: [Theme.down.opacity(0.35), Theme.violet.opacity(0.0)],
                                         startPoint: .top, endPoint: .bottom))
                Sparkline(points: points, closed: false)
                    .stroke(LinearGradient(colors: [Theme.down, Theme.violet, Theme.up],
                                           startPoint: .leading, endPoint: .trailing),
                            style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    .shadow(color: Theme.down.opacity(0.6), radius: 5)
            }
            .frame(height: 40)
        }
        .padding(12)
        .card()
    }

    private func rateLabel(_ symbol: String, _ value: UInt64, _ color: Color) -> some View {
        HStack(spacing: 3) {
            Image(systemName: symbol).font(.system(size: 9, weight: .heavy)).foregroundStyle(color)
            Text("\(formatBytes(value))/s").font(.system(size: 11, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText())
        }
    }
}

/// Lets a whole series of points interpolate, so the graph flows into each new sample.
struct AnimatableVector: VectorArithmetic {
    var values: [Double]

    static var zero: Self { Self(values: []) }
    static func + (a: Self, b: Self) -> Self { combine(a, b, +) }
    static func - (a: Self, b: Self) -> Self { combine(a, b, -) }
    mutating func scale(by rhs: Double) { values = values.map { $0 * rhs } }
    var magnitudeSquared: Double { values.reduce(0) { $0 + $1 * $1 } }

    private static func combine(_ a: Self, _ b: Self, _ op: (Double, Double) -> Double) -> Self {
        let n = max(a.values.count, b.values.count)
        return Self(values: (0..<n).map { i in
            op(i < a.values.count ? a.values[i] : 0, i < b.values.count ? b.values[i] : 0)
        })
    }
}

struct Sparkline: Shape {
    var points: AnimatableVector
    let closed: Bool

    var animatableData: AnimatableVector {
        get { points }
        set { points = newValue }
    }

    func path(in r: CGRect) -> Path {
        let v = points.values
        guard v.count > 1 else { return Path() }
        let step = r.width / CGFloat(v.count - 1)
        func pt(_ i: Int) -> CGPoint {
            CGPoint(x: r.minX + CGFloat(i) * step, y: r.maxY - CGFloat(min(max(v[i], 0), 1)) * r.height)
        }
        var p = Path()
        p.move(to: pt(0))
        for i in 1..<v.count {
            let a = pt(i - 1), b = pt(i), mid = (a.x + b.x) / 2
            p.addCurve(to: b, control1: CGPoint(x: mid, y: a.y), control2: CGPoint(x: mid, y: b.y))
        }
        if closed {
            p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
            p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
            p.closeSubpath()
        }
        return p
    }
}

// MARK: - App list

private let rowHeight: CGFloat = 46
private let rowSpacing: CGFloat = 6

struct AppList: View {
    let apps: [AppEntry]
    let paths: [String: String]
    let total: UInt64
    let grown: Bool

    var body: some View {
        let top = Double(apps.first?.value.total ?? 1)
        // Fits six apps before scrolling; a ScrollView in a menu-bar window otherwise
        // shrinks to its minimum height.
        let visible = CGFloat(min(apps.count, 6))
        ScrollView(showsIndicators: false) {
            VStack(spacing: rowSpacing) {
                ForEach(Array(apps.enumerated()), id: \.element.key) { i, app in
                    AppRow(rank: i, name: app.key, path: paths[app.key], usage: app.value,
                           fraction: grown ? Double(app.value.total) / max(top, 1) : 0,
                           share: total > 0 ? Double(app.value.total) / Double(total) : 0)
                        .transition(.asymmetric(insertion: .move(edge: .top).combined(with: .opacity),
                                                removal: .opacity))
                }
            }
        }
        .frame(height: visible * rowHeight + max(0, visible - 1) * rowSpacing)
    }
}

struct AppRow: View {
    let rank: Int
    let name: String
    let path: String?
    let usage: Usage
    let fraction: Double
    let share: Double
    @StateObject private var hover = Flag()

    var body: some View {
        let color = Theme.color(rank: rank)
        HStack(spacing: 10) {
            AppIcon(name: name, path: path, color: color)
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(name).font(.system(size: 12.5, weight: .medium)).lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 4)
                    if hover.on {
                        Text("↓ \(formatBytes(usage.rx))  ↑ \(formatBytes(usage.tx))")
                            .font(.system(size: 10.5, weight: .medium, design: .rounded))
                            .foregroundStyle(.white.opacity(0.7))
                            .transition(.opacity.combined(with: .move(edge: .trailing)))
                    } else {
                        Text("\(Int((share * 100).rounded()))%")
                            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(color.opacity(0.9))
                            .contentTransition(.numericText())
                        Text(formatBytes(usage.total))
                            .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                    }
                }
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.08))
                        Capsule()
                            .fill(LinearGradient(colors: [color.opacity(0.75), color],
                                                 startPoint: .leading, endPoint: .trailing))
                            .frame(width: max(6, g.size.width * fraction))
                            .shadow(color: color.opacity(0.55), radius: 4)
                    }
                }
                .frame(height: 6)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: rowHeight)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(.white.opacity(hover.on ? 0.10 : 0.045)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(hover.on ? color.opacity(0.45) : .white.opacity(0.06)))
        .onHover { h in withAnimation(.easeOut(duration: 0.18)) { hover.on = h } }
    }
}

struct AppIcon: View {
    let name: String
    let path: String?
    let color: Color

    var body: some View {
        if let icon = path.flatMap(AppIcon.icon) {
            Image(nsImage: icon).resizable().frame(width: 26, height: 26)
        } else {
            // Command-line tools and daemons have no icon; a colored monogram keeps rows distinct.
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(LinearGradient(colors: [color, color.opacity(0.55)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 24, height: 24)
                .overlay(Text(name.prefix(1).uppercased())
                    .font(.system(size: 12, weight: .heavy, design: .rounded)))
                .padding(1)
        }
    }

    @MainActor private static var cache: [String: NSImage] = [:]

    @MainActor private static func icon(_ path: String) -> NSImage? {
        if let hit = cache[path] { return hit }
        guard FileManager.default.fileExists(atPath: path) else { return nil }
        let img = NSWorkspace.shared.icon(forFile: path)
        cache[path] = img
        return img
    }
}

func splitBytes(_ b: UInt64) -> (String, String) {
    let s = formatBytes(b)
    guard let i = s.lastIndex(of: " ") else { return (s, "") }
    return (String(s[..<i]), String(s[s.index(after: i)...]))
}

// MARK: - Updates

struct UpdateBar: View {
    @ObservedObject var updater: Updater

    var body: some View {
        HStack(spacing: 8) {
            switch updater.phase {
            case .available(let rel):
                Image(systemName: "arrow.down.circle.fill").foregroundStyle(Theme.down)
                Text("Version \(rel.version) is available").font(.system(size: 11, weight: .semibold))
                Spacer()
                pill("Update") { Task { await updater.install(rel) } }
            case .installing(let msg):
                ProgressView().controlSize(.small)
                Text(msg).font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.7))
                Spacer()
            case .failed(let msg):
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Color(hex: 0xFBBF24))
                Text(msg).font(.system(size: 10.5, weight: .medium)).foregroundStyle(.white.opacity(0.7))
                    .lineLimit(2).help(msg)
                Spacer()
                pill("Releases") { NSWorkspace.shared.open(Updater.releasesPage) }
            default:
                Text("v\(updater.version)").font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.45))
                Toggle("Auto-update", isOn: $updater.autoInstall)
                    .toggleStyle(.checkbox).controlSize(.small)
                    .font(.system(size: 10.5, weight: .medium)).foregroundStyle(.white.opacity(0.6))
                Spacer()
                if updater.phase == .checking {
                    ProgressView().controlSize(.mini)
                } else {
                    pill(updater.phase == .upToDate ? "Up to date" : "Check for updates") {
                        Task { await updater.check(userInitiated: true) }
                    }
                }
            }
        }
        .padding(.horizontal, 4)
        .animation(.easeOut(duration: 0.2), value: updater.phase)
    }

    private func pill(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 10.5, weight: .semibold))
                .padding(.horizontal, 10).padding(.vertical, 4)
                .background(Capsule().fill(.white.opacity(0.08)))
                .overlay(Capsule().strokeBorder(.white.opacity(0.12)))
        }
        .buttonStyle(.plain)
    }
}
