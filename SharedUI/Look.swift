import SwiftUI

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

/// The sunrise behind the widget and the app's header.
struct Dawn: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.29, green: 0.20, blue: 0.45), Color(red: 0.11, green: 0.11, blue: 0.25)],
                           startPoint: .topLeading, endPoint: .bottom)
            GeometryReader { geo in
                RadialGradient(colors: [Color(red: 0.95, green: 0.58, blue: 0.42), Color(red: 0.89, green: 0.41, blue: 0.44).opacity(0.75), Color.clear],
                               center: .topTrailing, startRadius: 0, endRadius: max(geo.size.width, geo.size.height) * 0.7)
            }
        }
    }
}

struct Ring: View {
    var value: Double
    var target: Double
    var color: Color
    var size: CGFloat = 50

    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.2), lineWidth: size * 0.12)
            Circle()
                .trim(from: 0, to: CGFloat(min(1, max(0, value / target))))
                .stroke(color, style: StrokeStyle(lineWidth: size * 0.12, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text(Look.short(value))
                .font(.system(size: size * 0.28, weight: .bold, design: .rounded))
                .foregroundStyle(Color.white)
        }
        .padding(size * 0.06)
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
