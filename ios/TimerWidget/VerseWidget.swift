import SwiftUI
import WidgetKit

/// Home screen widget with today's Verse of the day.
///
/// The app feeds it through `home_widget` (lib/features/home/presentation/
/// utils/verse_home_widget.dart): each time it loads the week of verses it
/// saves today's verse and the labels, in the app language, to the App Group
/// and reloads this widget. The widget never calls the API. A saved verse
/// from an earlier day gives way to "Today's verse is ready" at local
/// midnight, until the app runs again.
struct VerseWidget: Widget {
  /// Must match `verseHomeWidgetIOSName` in the Dart code.
  let kind = "VerseWidget"

  var body: some WidgetConfiguration {
    StaticConfiguration(kind: kind, provider: VerseProvider()) { entry in
      VerseWidgetView(entry: entry)
    }
    .configurationDisplayName("Verse of the day")
    .description("A verse from WeBuddhist each day.")
    .supportedFamilies([.systemSmall, .systemMedium])
  }
}

/// What the app saved, as of [date].
struct VerseEntry: TimelineEntry {
  let date: Date
  let text: String?
  let source: String?
  /// `YYYY-MM-DD`, the day the verse is for.
  let verseDate: String?
  let label: String
  let ready: String
  let open: String

  /// True when there is no verse for [date]'s local day.
  var isStale: Bool {
    guard let text, !text.isEmpty, let verseDate else { return true }
    return verseDate != VerseEntry.dayKey(date)
  }

  /// The app saves Gregorian dates, so this must not follow the user's
  /// chosen calendar: with the Buddhist calendar the year is 543 ahead.
  private static let gregorian: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .autoupdatingCurrent
    return calendar
  }()

  static func dayKey(_ date: Date) -> String {
    let parts = gregorian.dateComponents([.year, .month, .day], from: date)
    return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
  }

  /// The gallery's preview and the redacted placeholder.
  static func sample(at date: Date) -> VerseEntry {
    VerseEntry(
      date: date,
      text: "All that we are is the result of what we have thought: it is founded on our thoughts, it is made up of our thoughts.",
      source: "Dhammapada 1",
      verseDate: dayKey(date),
      label: "Verse of the day",
      ready: "Today's verse is ready.",
      open: "Open WeBuddhist"
    )
  }
}

struct VerseProvider: TimelineProvider {
  /// `group.<app bundle id>`, set per flavor in Info.plist from the
  /// `APP_GROUP_BASE_ID` build setting. The app's `HomeWidget.setAppGroupId`
  /// uses the same name.
  private var defaults: UserDefaults? {
    guard let group = Bundle.main.object(forInfoDictionaryKey: "AppGroupId") as? String
    else { return nil }
    return UserDefaults(suiteName: group)
  }

  func placeholder(in context: Context) -> VerseEntry {
    VerseEntry.sample(at: Date())
  }

  func getSnapshot(in context: Context, completion: @escaping (VerseEntry) -> Void) {
    let entry = load(at: Date())
    // The widget gallery shows a sample until the app has saved a verse.
    completion(context.isPreview && entry.text == nil ? VerseEntry.sample(at: Date()) : entry)
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<VerseEntry>) -> Void) {
    let now = Date()
    let midnight = Calendar.current.nextDate(
      after: now,
      matching: DateComponents(hour: 0, minute: 0, second: 0),
      matchingPolicy: .nextTime
    ) ?? now.addingTimeInterval(24 * 60 * 60)
    // Today's verse now, the "ready" prompt from midnight; then ask again.
    completion(Timeline(entries: [load(at: now), load(at: midnight)], policy: .atEnd))
  }

  private func load(at date: Date) -> VerseEntry {
    let prefs = defaults
    return VerseEntry(
      date: date,
      text: prefs?.string(forKey: "verse_text"),
      source: prefs?.string(forKey: "verse_source"),
      verseDate: prefs?.string(forKey: "verse_date"),
      label: prefs?.string(forKey: "verse_label") ?? "Verse of the day",
      ready: prefs?.string(forKey: "verse_ready") ?? "Today's verse is ready.",
      open: prefs?.string(forKey: "verse_open") ?? "Open WeBuddhist"
    )
  }
}

/// Temple Red (AppColors.primary), and its lighter tint on dark backgrounds.
private let templeRed = Color(
  UIColor { traits in
    traits.userInterfaceStyle == .dark
      ? UIColor(red: 0xED / 255, green: 0x66 / 255, blue: 0x69 / 255, alpha: 1)
      : UIColor(red: 0xE9 / 255, green: 0x40 / 255, blue: 0x43 / 255, alpha: 1)
  }
)

struct VerseWidgetView: View {
  let entry: VerseEntry
  @Environment(\.widgetFamily) private var family

  /// Opens Home on the Home tab through the app's first-party link handler;
  /// `homeWidget` marks the open as the widget's for analytics.
  private static let tapURL = URL(string: "https://webuddhist.com/open/verse?homeWidget")!

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      header
      if entry.isStale {
        stale
      } else {
        verse
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .widgetURL(Self.tapURL)
    .verseWidgetBackground()
  }

  private var header: some View {
    HStack(spacing: 5) {
      Image("AppLogo")
        .resizable()
        .scaledToFit()
        .frame(width: 14, height: 14)
        .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
      Text(entry.label)
        .font(.caption2.weight(.semibold))
        .foregroundColor(templeRed)
        .lineLimit(1)
    }
  }

  /// The largest size the verse starts from; it shrinks until it fits the
  /// space left under the header, so short and long verses both fill it.
  private var verseFontSize: CGFloat { family == .systemSmall ? 20 : 24 }

  /// Never smaller than 11pt: past that a long verse is cut with "…" instead.
  private var verseMinScale: CGFloat { 11 / verseFontSize }

  private var verse: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(entry.text ?? "")
        .font(.system(size: verseFontSize, design: .serif))
        .foregroundColor(.primary)
        .lineSpacing(2)
        .minimumScaleFactor(verseMinScale)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      if let source = entry.source, !source.isEmpty {
        Text(source)
          .font(.caption2)
          .foregroundColor(.secondary)
          .lineLimit(1)
      }
    }
  }

  private var stale: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(entry.ready)
        .font(.system(size: verseFontSize, design: .serif))
        .foregroundColor(.secondary)
        .minimumScaleFactor(0.5)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
      Text(entry.open)
        .font(.caption2.weight(.semibold))
        .foregroundColor(.white)
        .lineLimit(1)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Capsule().fill(templeRed))
    }
  }
}

private extension View {
  /// iOS 17 needs the background declared, or the widget shows a prompt to
  /// adopt the API instead of its content.
  @ViewBuilder
  func verseWidgetBackground() -> some View {
    if #available(iOS 17.0, *) {
      containerBackground(for: .widget) { Color(UIColor.systemBackground) }
    } else {
      padding().background(Color(UIColor.systemBackground))
    }
  }
}
