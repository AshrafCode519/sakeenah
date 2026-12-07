import SwiftUI
import WidgetKit

fileprivate enum SakeenahWidgetDefaults {
  static let suiteName = "group.com.sakeenah.sakeenah"

  static var store: UserDefaults {
    UserDefaults(suiteName: suiteName) ?? UserDefaults.standard
  }

  static func toArabicDigits(_ value: Int) -> String {
    let map: [Character: Character] = [
      "0": "٠", "1": "١", "2": "٢", "3": "٣", "4": "٤",
      "5": "٥", "6": "٦", "7": "٧", "8": "٨", "9": "٩",
    ]
    return String(String(value).map { map[$0] ?? $0 })
  }
}

fileprivate struct SakeenahEntry: TimelineEntry {
  let date: Date
  let cityName: String
  let hijriDate: String
  let nextPrayerName: String
  let nextPrayerTime: String
  let nextPrayerDate: Date?
  let ayahText: String
  let ayahRef: String
  let dhikrText: String
  let dhikrCount: Int
  let dhikrTarget: Int
}

fileprivate struct SakeenahProvider: TimelineProvider {
  func placeholder(in context: Context) -> SakeenahEntry {
    loadEntry(at: Date())
  }

  func getSnapshot(in context: Context, completion: @escaping (SakeenahEntry) -> Void) {
    completion(loadEntry(at: Date()))
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<SakeenahEntry>) -> Void) {
    let now = Date()
    let entry = loadEntry(at: now)
    let nextRefresh = entry.nextPrayerDate ?? Calendar.current.date(byAdding: .minute, value: 30, to: now)!
    completion(Timeline(entries: [entry], policy: .after(nextRefresh)))
  }

  private func loadEntry(at now: Date) -> SakeenahEntry {
    let d = SakeenahWidgetDefaults.store
    var prayerName = d.string(forKey: "widget_nextPrayerName") ?? "الفجر"
    var prayerTime = d.string(forKey: "widget_nextPrayerTimeFormatted") ?? "--:--"
    let savedEpochMs = d.double(forKey: "widget_nextPrayerEpochMs")
    var prayerDate: Date? = savedEpochMs > 0 ? Date(timeIntervalSince1970: savedEpochMs / 1000.0) : nil

    if let rawJson = d.string(forKey: "widget_upcomingPrayersJson"),
       let data = rawJson.data(using: .utf8),
       let items = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
      let nowMs = now.timeIntervalSince1970 * 1000.0
      for item in items {
        if let epoch = item["epochMs"] as? Double, epoch > nowMs {
          prayerName = item["name"] as? String ?? prayerName
          prayerTime = item["timeFormatted"] as? String ?? prayerTime
          prayerDate = Date(timeIntervalSince1970: epoch / 1000.0)
          break
        }
      }
    }

    let dhikrTarget = d.object(forKey: "widget_dhikrTarget") as? Int ?? 33
    return SakeenahEntry(
      date: now,
      cityName: d.string(forKey: "widget_cityName") ?? "القاهرة",
      hijriDate: d.string(forKey: "widget_hijriDate") ?? "سَكِينة",
      nextPrayerName: prayerName,
      nextPrayerTime: prayerTime,
      nextPrayerDate: prayerDate,
      ayahText: d.string(forKey: "widget_ayahText") ?? "أَلَا بِذِكْرِ اللَّهِ تَطْمَئِنُّ الْقُلُوبُ",
      ayahRef: d.string(forKey: "widget_ayahRef") ?? "سورة الرعد • آية ٢٨",
      dhikrText: d.string(forKey: "widget_dhikrText") ?? "سُبْحَانَ اللَّهِ",
      dhikrCount: d.integer(forKey: "widget_dhikrCount"),
      dhikrTarget: dhikrTarget
    )
  }
}

fileprivate extension Color {
  static let sakeenahEmeraldDark = Color(red: 0.04, green: 0.18, blue: 0.14)
  static let sakeenahEmerald = Color(red: 0.08, green: 0.33, blue: 0.25)
  static let sakeenahGold = Color(red: 0.83, green: 0.69, blue: 0.22)
  static let sakeenahMint = Color(red: 0.72, green: 0.88, blue: 0.82)
}

@available(iOS 14.0, *)
fileprivate struct WidgetCardBackground: ViewModifier {
  func body(content: Content) -> some View {
    let grad = LinearGradient(
      colors: [.sakeenahEmeraldDark, .sakeenahEmerald],
      startPoint: .topLeading,
      endPoint: .bottomTrailing
    )
    if #available(iOS 17.0, *) {
      content.containerBackground(grad, for: .widget)
    } else {
      content.background(grad)
    }
  }
}

struct NextPrayerWidgetView: View {
  let entry: SakeenahEntry

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack {
        Text(entry.cityName)
          .font(.caption.bold())
          .foregroundColor(.sakeenahGold)
          .lineLimit(1)
        Spacer()
        Text(entry.hijriDate)
          .font(.caption2)
          .foregroundColor(.sakeenahMint)
          .lineLimit(1)
      }
      Text("الصلاة القادمة: \(entry.nextPrayerName)")
        .font(.headline.bold())
        .foregroundColor(.white)
        .lineLimit(1)
      HStack {
        Text(entry.nextPrayerTime)
          .font(.subheadline.bold())
          .foregroundColor(.sakeenahGold)
        Spacer()
        if let target = entry.nextPrayerDate, target > Date() {
          Text(target, style: .timer)
            .font(.caption.monospacedDigit().bold())
            .foregroundColor(.white)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Color.sakeenahGold.opacity(0.22))
            .cornerRadius(8)
        }
      }
    }
    .environment(\.layoutDirection, .rightToLeft)
    .padding(14)
    .modifier(WidgetCardBackground())
  }
}

struct AyahOfDayWidgetView: View {
  let entry: SakeenahEntry

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text("آية اليوم")
        .font(.caption.bold())
        .foregroundColor(.sakeenahGold)
      Text(entry.ayahText)
        .font(.subheadline)
        .foregroundColor(.white)
        .lineLimit(4)
        .multilineTextAlignment(.leading)
      Spacer(minLength: 0)
      Text(entry.ayahRef)
        .font(.caption2)
        .foregroundColor(.sakeenahMint)
        .lineLimit(1)
    }
    .environment(\.layoutDirection, .rightToLeft)
    .padding(14)
    .modifier(WidgetCardBackground())
  }
}

struct DhikrWidgetView: View {
  let entry: SakeenahEntry

  private var countText: String {
    let c = SakeenahWidgetDefaults.toArabicDigits(entry.dhikrCount)
    if entry.dhikrTarget > 0 {
      return "\(c) / \(SakeenahWidgetDefaults.toArabicDigits(entry.dhikrTarget))"
    }
    return c
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text("عدّاد الأذكار")
        .font(.caption.bold())
        .foregroundColor(.sakeenahGold)
      Text(entry.dhikrText)
        .font(.headline.bold())
        .foregroundColor(.white)
        .lineLimit(2)
      Spacer(minLength: 0)
      Text(countText)
        .font(.title3.bold())
        .foregroundColor(.sakeenahGold)
    }
    .environment(\.layoutDirection, .rightToLeft)
    .padding(14)
    .modifier(WidgetCardBackground())
  }
}

struct NextPrayerWidget: Widget {
  let kind = "SakeenahNextPrayerWidget"

  var body: some WidgetConfiguration {
    StaticConfiguration(kind: kind, provider: SakeenahProvider()) { entry in
      NextPrayerWidgetView(entry: entry)
    }
    .configurationDisplayName("الصلاة القادمة")
    .description("مواقيت الصلاة: الصلاة القادمة والعد التنازلي")
    .supportedFamilies([.systemSmall, .systemMedium])
  }
}

struct AyahOfDayWidget: Widget {
  let kind = "SakeenahAyahOfDayWidget"

  var body: some WidgetConfiguration {
    StaticConfiguration(kind: kind, provider: SakeenahProvider()) { entry in
      AyahOfDayWidgetView(entry: entry)
    }
    .configurationDisplayName("آية اليوم")
    .description("آية اليوم من القرآن الكريم")
    .supportedFamilies([.systemMedium])
  }
}

struct DhikrWidget: Widget {
  let kind = "SakeenahDhikrWidget"

  var body: some WidgetConfiguration {
    StaticConfiguration(kind: kind, provider: SakeenahProvider()) { entry in
      DhikrWidgetView(entry: entry)
    }
    .configurationDisplayName("عدّاد الأذكار")
    .description("متابعة ذكر السبحة اليومي")
    .supportedFamilies([.systemSmall, .systemMedium])
  }
}

@main
struct SakeenahWidgetsBundle: WidgetBundle {
  var body: some Widget {
    NextPrayerWidget()
    AyahOfDayWidget()
    DhikrWidget()
  }
}
