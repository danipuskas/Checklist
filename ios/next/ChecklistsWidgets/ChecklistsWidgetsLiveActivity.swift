import ActivityKit
import SwiftUI
import WidgetKit

// MARK: - The countdown on the Lock Screen and in the Dynamic Island

struct FlightLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: FlightActivityAttributes.self) { context in
            LockScreenFlightView(state: context.state)
                .activitySystemActionForegroundColor(Shared.accent)
        } dynamicIsland: { context in
            let first = context.state.items.first
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    if let first {
                        Label(ItemRow.title(first), systemImage: ItemRow.icon(first))
                            .font(.headline).foregroundStyle(ItemRow.tint(first)).lineLimit(1)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if let first {
                        ItemTimer(item: first).font(.title2.weight(.semibold)).monospacedDigit()
                            .multilineTextAlignment(.trailing).frame(maxWidth: 120, alignment: .trailing)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 6) {
                        if let first, !first.sub.isEmpty {
                            Text(first.sub).font(.caption).foregroundStyle(.secondary)
                        }
                        ForEach(Array(context.state.items.dropFirst()), id: \.self) { ItemRow(item: $0, compact: true) }
                        if !context.state.route.isEmpty {
                            Text(context.state.route).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } compactLeading: {
                if let first { Image(systemName: ItemRow.icon(first)).foregroundStyle(ItemRow.tint(first)) }
            } compactTrailing: {
                if let first {
                    ItemTimer(item: first).monospacedDigit().foregroundStyle(ItemRow.tint(first))
                        .multilineTextAlignment(.trailing).frame(maxWidth: 58, alignment: .trailing)
                }
            } minimal: {
                if let first { Image(systemName: ItemRow.icon(first)).foregroundStyle(ItemRow.tint(first)) }
            }
        }
    }
}

struct LockScreenFlightView: View {
    let state: FlightActivityAttributes.ContentState

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Shared.accent)
                Text("Checklists").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Spacer(minLength: 8)
                Text(state.route).font(.caption.weight(.semibold)).foregroundStyle(.secondary).lineLimit(1)
            }
            ForEach(Array(state.items.prefix(2).enumerated()), id: \.offset) { pair in
                if pair.offset > 0 { Divider() }
                ItemRow(item: pair.element)
            }
        }
        .padding(16)
    }
}

/// One countdown: its name, when, and the time left, ticking by itself.
struct ItemRow: View {
    let item: FlightActivityAttributes.Item
    var compact = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 10) {
                Image(systemName: Self.icon(item)).font(compact ? .subheadline : .title3).foregroundStyle(Self.tint(item))
                VStack(alignment: .leading, spacing: 1) {
                    Text(Self.title(item)).font(compact ? .subheadline.weight(.semibold) : .headline).lineLimit(1)
                    if !item.sub.isEmpty { Text(item.sub).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                }
                Spacer(minLength: 8)
                ItemTimer(item: item)
                    .font(compact ? .headline : .system(size: 32, weight: .bold, design: .rounded))
                    .monospacedDigit().foregroundStyle(Self.tint(item))
                    .multilineTextAlignment(.trailing).frame(maxWidth: compact ? 90 : 150, alignment: .trailing)
            }
            if !compact, item.kind == "rest", let start = item.start, start < item.end, Date() >= start {
                ProgressView(timerInterval: start...item.end, countsDown: false, label: { EmptyView() }, currentValueLabel: { EmptyView() })
                    .tint(Self.tint(item))
            }
        }
    }

    static func icon(_ item: FlightActivityAttributes.Item) -> String { item.kind == "rest" ? "moon.zzz.fill" : "timer" }
    static func tint(_ item: FlightActivityAttributes.Item) -> Color { item.kind == "rest" ? Shared.rest : Shared.accent }
    /// For a rest: "To your rest" before it, "Rest left" during it (iOS redraws at the start)
    static func title(_ item: FlightActivityAttributes.Item) -> String {
        guard item.kind == "rest" else { return item.title }
        if let start = item.start, Date() < start { return "To your rest" }
        return "Rest left"
    }
}

/// Counts down by itself: to the end; for a rest, to its start and then to its end.
struct ItemTimer: View {
    let item: FlightActivityAttributes.Item

    var body: some View {
        let now = Date()
        if item.kind == "rest", let start = item.start, now < start {
            Text(timerInterval: now...start, countsDown: true)
        } else {
            Text(timerInterval: min(now, item.end)...item.end, countsDown: true)
        }
    }
}
