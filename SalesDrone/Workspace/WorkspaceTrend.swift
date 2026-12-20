import Charts
import Dynatrace
import SwiftUI

struct ActivityTrend {
    enum Metric: String, CaseIterable {
        case calls = "Calls", connected = "Connected", leads = "New leads"

        func count(_ day: DashboardSnapshot.Day) -> Int {
            switch self {
            case .calls: day.calls
            case .connected: day.connected
            case .leads: day.newLeads
            }
        }
    }

    struct Sample: Identifiable {
        let id: String
        let label: String
        let count: Int
    }

    let samples: [Sample]
    let previous: Int?
    let recent: Int

    init(days: [DashboardSnapshot.Day], metric: Metric) {
        // API dates are calendar days. Keep their labels independent of the phone's time zone.
        let calendar = Calendar(identifier: .gregorian)
        let ordered = days.sorted { $0.date < $1.date }
        let dates = ordered.map { day -> Date? in
            let parts = day.date.split(separator: "-", omittingEmptySubsequences: false)
            guard parts.map(\.count) == [4, 2, 2], parts.allSatisfy({ $0.allSatisfy(\.isNumber) }),
                let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2])
            else { return nil }
            // Calendar.date(from:) alone rolls invalid dates into the following month.
            let components = DateComponents(year: year, month: month, day: day)
            guard components.isValidDate(in: calendar) else { return nil }
            return calendar.date(from: components)
        }
        samples = zip(ordered, dates).map { day, date in
            Sample(id: day.date, label: date?.formatted(.dateTime.month(.abbreviated).day()) ?? day.date, count: metric.count(day))
        }
        // Never turn missing dates into zero activity or compare unequal windows.
        if dates.count == 14, zip(dates, dates.dropFirst()).allSatisfy({ a, b in
            guard let a, let b else { return false }
            return calendar.dateComponents([.day], from: a, to: b).day == 1
        }) {
            previous = samples.prefix(7).reduce(0) { $0 + $1.count }
            recent = samples.suffix(7).reduce(0) { $0 + $1.count }
        } else {
            previous = nil
            recent = samples.reduce(0) { $0 + $1.count }
        }
    }
}

/// Compare the two halves of the server's activity window without requesting another report.
struct WorkspaceTrend: View {
    let days: [DashboardSnapshot.Day]
    @State private var metric = ActivityTrend.Metric.calls
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let trend = ActivityTrend(days: days, metric: metric)
        VStack(alignment: .leading, spacing: 14) {
            Text("Activity").font(.title2.bold()).accessibilityAddTraits(.isHeader)
            if let first = trend.samples.first, let last = trend.samples.last {
                if typeSize.isAccessibilitySize {
                    selector.pickerStyle(.menu)
                } else {
                    selector.pickerStyle(.segmented)
                }
                let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
                layout {
                    if let previous = trend.previous {
                        total("Previous 7 days", value: previous, color: .secondary, id: "previous")
                        total("Last 7 days", value: trend.recent, color: .accentColor, id: "recent")
                    } else {
                        total("Total shown", value: trend.recent, color: .accentColor, id: "recent")
                    }
                }
                if let peak = trend.samples.map(\.count).max(), peak > 0 {
                    bars(trend, peak: peak)
                } else {
                    Text("No activity for this measure")
                        .foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 96)
                }
                HStack {
                    Text(first.label)
                    Spacer()
                    if first.id != last.id { Text(last.label) }
                }.font(.caption).foregroundStyle(.secondary)
            } else {
                Text("No activity data available").foregroundStyle(.secondary)
            }
        }
    }

    private var selector: some View {
        Picker("Activity metric", selection: $metric.trackingSelection("Change workspace metric")) {
            ForEach(ActivityTrend.Metric.allCases, id: \.self) { option in
                Text(option.rawValue).tag(option)
            }
        }
        .accessibilityIdentifier("workspace.metric")
        .withCustomInstrumentationConfig(.useControlName("Change workspace metric"), .doNotReportStateVariable)
    }

    private func total(_ label: String, value: Int, color: Color, id: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.subheadline).foregroundStyle(.secondary)
            Text(value, format: .number).font(.largeTitle.weight(.semibold)).monospacedDigit().foregroundStyle(color)
        }.frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(metric.rawValue), \(label)")
            .accessibilityValue(value.formatted())
            .accessibilityIdentifier("workspace.total." + id)
    }

    private func bars(_ trend: ActivityTrend, peak: Int) -> some View {
        Chart(Array(trend.samples.enumerated()), id: \.element.id) { index, sample in
            BarMark(x: .value("Day", sample.id), y: .value(metric.rawValue, sample.count))
                .foregroundStyle(trend.previous != nil && index < 7 ? Color.secondary : Color.accentColor)
                .cornerRadius(3)
                .accessibilityLabel(sample.label)
                .accessibilityValue("\(sample.count.formatted()) \(metric.rawValue)")
        }
        .chartXAxis(.hidden)
        .chartYAxis {
            AxisMarks(position: .leading, values: .stride(by: max(1.0, ceil(Double(peak) / 3)))) {
                AxisGridLine()
                AxisValueLabel()
            }
        }
        .frame(height: 125)
    }
}
