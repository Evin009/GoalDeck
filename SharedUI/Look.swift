import SwiftUI
import WidgetKit

enum Look {
    static let colors: [Color] = [sky, peach, mint, lilac, rose, gold]
    static func color(_ index: Int) -> Color { colors[abs(index) % colors.count] }

    static let sky = Color(red: 0.55, green: 0.77, blue: 1.0)
    static let rose = Color(red: 1.0, green: 0.62, blue: 0.69)
    static let gold = Color(red: 1.0, green: 0.84, blue: 0.48)
    static let mint = Color(red: 0.56, green: 0.90, blue: 0.71)
    static let peach = Color(red: 1.0, green: 0.67, blue: 0.49)
    static let lilac = Color(red: 0.78, green: 0.68, blue: 1.0)

    static func area(_ name: String) -> Color {
        switch name {
        case "Career": return sky
        case "Wellbeing": return rose
        case "Money": return gold
        case "Mind": return mint
        default: return lilac
        }
    }

    static func metric(_ m: Metric) -> Color {
        switch m {
        case .leetcode: return gold
        case .commits: return mint
        case .calories: return peach
        case .water: return sky
        case .sleep: return lilac
        }
    }

    static func icon(_ m: Metric) -> String {
        switch m {
        case .leetcode: return "chevron.left.forwardslash.chevron.right"
        case .commits: return "arrow.triangle.branch"
        case .calories: return "flame.fill"
        case .water: return "drop.fill"
        case .sleep: return "moon.fill"
        }
    }

    static func name(_ m: Metric) -> String {
        switch m {
        case .leetcode: return "NeetCode"
        case .commits: return "Commits"
        case .calories: return "Calories"
        case .water: return "Water"
        case .sleep: return "Sleep"
        }
    }

    static func short(_ value: Double) -> String {
        if value >= 1000 { return String(format: "%.1fk", value / 1000) }
        return value == value.rounded() ? String(Int(value)) : String(format: "%.1f", value)
    }

    static func stars(_ n: Int) -> String {
        String(repeating: "★", count: n) + String(repeating: "☆", count: max(0, Metric.wins.count - n))
    }
}

/// Dusty, low-shine shades for the widget. Each metric runs between two of them.
enum Matte {
    static func rgb(_ hex: Int) -> Color {
        Color(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
    static let plum = rgb(0x5B4378), clay = rgb(0x8A4A55)
    static let accent = [rgb(0xA58BC4), rgb(0xA8607F)]
    static let gold = [rgb(0xD9B27C), rgb(0xB07A52)]

    static func metric(_ m: Metric) -> [Color] {
        switch m {
        case .leetcode: return gold
        case .commits: return [rgb(0x93C1A8), rgb(0x4F8A80)]
        case .calories: return [rgb(0xD69290), rgb(0xA45670)]
        case .water: return [rgb(0x8FB0D4), rgb(0x5A6FA6)]
        case .sleep: return accent
        }
    }

    static func tone(_ index: Int) -> Color {
        let all = [Metric.water, .calories, .commits, .sleep, .calories, .leetcode]
        return metric(all[abs(index) % all.count])[0]
    }
    static func area(_ name: String) -> Color {
        switch name {
        case "Career": return metric(.water)[0]
        case "Wellbeing": return metric(.calories)[0]
        case "Money": return gold[0]
        case "Mind": return metric(.commits)[0]
        default: return accent[0]
        }
    }

    static let text = rgb(0xECE8F0)

    static func color(_ source: Priority.Source) -> Color {
        switch source {
        case .today, .pinned: return gold[0]
        case .claude: return accent[0]
        case .board: return metric(.water)[0]
        }
    }
    static func name(_ source: Priority.Source) -> String {
        switch source {
        case .today: return "Today"
        case .pinned: return "Pinned"
        case .claude: return "Claude"
        case .board: return "Board"
        }
    }
    static func icon(_ source: Priority.Source) -> String {
        switch source {
        case .today: return "sun.max.fill"
        case .pinned: return "pin.fill"
        case .claude: return "sparkles"
        case .board: return "arrow.right"
        }
    }

    static func fill(_ colors: [Color]) -> LinearGradient {
        LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

/// Charcoal with a faint plum and clay tint, and a fine grain that takes the shine off.
struct Night: View {
    /// The widget has a hairline edge; the app window does not.
    var edge = true
    var body: some View {
        ZStack {
            LinearGradient(colors: [Matte.rgb(0x18151F), Matte.rgb(0x0C0B0F)], startPoint: .topLeading, endPoint: .bottomTrailing)
            GeometryReader { geo in
                let reach = max(geo.size.width, geo.size.height)
                RadialGradient(colors: [Matte.plum.opacity(0.34), Color.clear], center: .topLeading,
                               startRadius: 0, endRadius: reach * 0.85)
                RadialGradient(colors: [Matte.clay.opacity(0.22), Color.clear], center: .bottomTrailing,
                               startRadius: 0, endRadius: reach * 0.75)
            }
            Canvas { context, size in
                // Fixed seed, so that the grain does not move between redraws.
                var seed: UInt64 = 7
                func next(_ limit: CGFloat) -> CGFloat {
                    seed = seed &* 6364136223846793005 &+ 1442695040888963407
                    return CGFloat(seed >> 33) / CGFloat(1 << 31) * limit
                }
                var light = Path(), dark = Path()
                for i in 0..<Int(size.width * size.height / 14) {
                    let dot = CGRect(x: next(size.width), y: next(size.height), width: 0.7, height: 0.7)
                    if i % 2 == 0 { light.addRect(dot) } else { dark.addRect(dot) }
                }
                context.fill(light, with: .color(.white.opacity(0.055)))
                context.fill(dark, with: .color(.black.opacity(0.22)))
            }
            if edge { ContainerRelativeShape().strokeBorder(Color.white.opacity(0.07), lineWidth: 1) }
        }
    }
}

struct Ring: View {
    var value: Double
    var target: Double
    var colors: [Color]
    var size: CGFloat = 50
    /// Shown in the middle in place of the number.
    var icon: String?

    var body: some View {
        let share = CGFloat(min(1, max(0, value / target)))
        ZStack {
            Circle().stroke(colors[0].opacity(0.16), lineWidth: size * 0.11)
            if share > 0 {
                Circle()
                    .trim(from: 0, to: share)
                    .stroke(Matte.fill(colors), style: StrokeStyle(lineWidth: size * 0.11, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .widgetAccentable()
            }
            if let icon {
                Image(systemName: icon).font(.system(size: size * 0.3, weight: .bold))
                    .foregroundStyle(colors[0])
            } else {
                Text(Look.short(value))
                    .font(.system(size: size * 0.27, weight: .bold, design: .rounded))
                    .foregroundStyle(Matte.text)
            }
        }
        .padding(size * 0.055)
        .frame(width: size, height: size)
    }
}

/// A progress bar with a tick where the plan expects you to be by now.
struct GoalBar: View {
    var progress: Progress
    var color: Color

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(color.opacity(0.25))
                Capsule().fill(color).frame(width: geo.size.width * CGFloat(progress.done))
                Rectangle().fill(Color.primary.opacity(0.6))
                    .frame(width: 2)
                    .offset(x: max(0, geo.size.width * CGFloat(progress.expected) - 2))
            }
        }
        .frame(height: 7)
        .accessibilityElement()
        .accessibilityLabel(Text("\(Int(progress.done * 100)) percent done, \(progress.status)"))
    }
}

struct ShareBar: View {
    var share: Double
    var color: Color

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(color.opacity(0.25))
                Capsule().fill(color).frame(width: geo.size.width * CGFloat(min(1, max(0, share))))
            }
        }
        .frame(height: 6)
    }
}
