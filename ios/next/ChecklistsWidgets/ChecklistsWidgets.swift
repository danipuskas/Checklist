import SwiftUI
import WidgetKit

// MARK: - Next flight: from the roster in Layover, with the report or pick-up time

struct FlightsEntry: TimelineEntry {
    let date: Date
    /// The flights still to come at `date`, soonest first
    let trips: [Trip]
}

struct FlightsProvider: TimelineProvider {
    func placeholder(in context: Context) -> FlightsEntry { FlightsEntry(date: Date(), trips: [Trip.sample]) }

    func getSnapshot(in context: Context, completion: @escaping (FlightsEntry) -> Void) {
        let all = Self.load(), now = Date()
        completion(FlightsEntry(date: now, trips: all.isEmpty && context.isPreview ? [Trip.sample] : Self.upcoming(all, at: now)))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<FlightsEntry>) -> Void) {
        let all = Self.load(), now = Date()
        // a fresh entry as each flight departs, so the widget moves on to the next one by itself
        let moments = [now] + all.map(\.departs).filter { $0 > now }.sorted().prefix(5)
        let entries = moments.map { FlightsEntry(date: $0, trips: Self.upcoming(all, at: $0)) }
        completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(6 * 3600))))
    }

    static func upcoming(_ all: [Trip], at date: Date) -> [Trip] {
        all.filter { $0.departs > date }.sorted { $0.std < $1.std }
    }

    static func load() -> [Trip] {
        guard let data = UserDefaults(suiteName: Shared.appGroup)?.data(forKey: Shared.tripsKey),
              let trips = try? JSONDecoder().decode([Trip].self, from: data) else { return [] }
        return trips
    }
}

struct NextFlightWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "NextFlight", provider: FlightsProvider()) { entry in
            NextFlightView(entry: entry)
                .containerBackground(for: .widget) { Color(UIColor.systemBackground) }
        }
        .configurationDisplayName("Next flight")
        .description("Your next flight from the roster in Layover, with the report or pick-up time.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline])
    }
}

struct NextFlightView: View {
    @Environment(\.widgetFamily) private var family
    let entry: FlightsEntry

    var body: some View {
        if let next = entry.trips.first {
            switch family {
            case .accessoryInline:
                Text("\(next.fno) \(next.dest) · \(Self.day(next.departs, next.zone, short: true)) \(Self.time(key(next).at, next.zone))")
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(next.fno) \(next.dep) → \(next.dest)").font(.headline).widgetAccentable()
                    Text("\(Self.day(next.departs, next.zone, short: true)) · \(key(next).label.lowercased()) \(Self.time(key(next).at, next.zone))")
                        .font(.subheadline)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            case .systemMedium:
                HStack(alignment: .top, spacing: 14) {
                    main(next)
                    Divider()
                    VStack(alignment: .leading, spacing: 8) {
                        Text("THEN").font(.caption2.weight(.bold)).foregroundStyle(.secondary)
                        ForEach(Array(entry.trips.dropFirst().prefix(2)), id: \.self) { t in
                            VStack(alignment: .leading, spacing: 1) {
                                Text("\(t.fno) \(t.dep) → \(t.dest)").font(.subheadline.weight(.semibold)).lineLimit(1)
                                Text(Self.day(t.departs, t.zone, short: false)).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            default:
                main(next)
            }
        } else {
            switch family {
            case .accessoryInline, .accessoryRectangular: Text("No flights in Layover")
            default:
                VStack(alignment: .leading, spacing: 4) {
                    Text("NEXT FLIGHT").font(.caption2.weight(.bold)).foregroundStyle(Shared.accent)
                    Spacer(minLength: 0)
                    Text("No flights in Layover").font(.headline)
                    Text("Import your roster in Checklists").font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func main(_ t: Trip) -> some View {
        let k = key(t)
        return VStack(alignment: .leading, spacing: 2) {
            Text("NEXT FLIGHT").font(.caption2.weight(.bold)).foregroundStyle(Shared.accent)
            Text(t.fno).font(.title2.weight(.bold)).lineLimit(1).minimumScaleFactor(0.7)
            Text("\(t.dep) → \(t.dest)").font(.headline).lineLimit(1)
            Text(Self.day(t.departs, t.zone, short: false)).font(.subheadline).foregroundStyle(.secondary)
            Spacer(minLength: 0)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(k.label).font(.caption).foregroundStyle(.secondary)
                Text(Self.time(k.at, t.zone)).font(.title3.weight(.bold)).monospacedDigit().foregroundStyle(Shared.accent)
            }
            Text("\(t.depCity) time").font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The time that matters most: pick-up on a layover, else report, else departure
    private func key(_ t: Trip) -> (label: String, at: Date) {
        if let p = t.pickup, p > entry.date { return ("Pick-up", p) }
        if let r = t.report { return ("Report", r) }
        return ("Off", t.departs)
    }

    static func time(_ d: Date, _ zone: TimeZone) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_GB"); f.timeZone = zone; f.dateFormat = "HH:mm"
        return f.string(from: d)
    }

    static func day(_ d: Date, _ zone: TimeZone, short: Bool) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_GB"); f.timeZone = zone; f.dateFormat = short ? "EEE d" : "EEE d MMM"
        return f.string(from: d)
    }
}
