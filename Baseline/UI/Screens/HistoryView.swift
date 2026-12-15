import BaselineCore
import SwiftUI

/// Every stored day, newest first, grouped by month.
struct HistoryView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let calendar = Calendar.current
        let months = Dictionary(grouping: model.days) { calendar.dateInterval(of: .month, for: $0)!.start }
        let ordered = months.keys.sorted(by: >)

        List {
            ForEach(ordered, id: \.self) { month in
                Section {
                    ForEach(months[month]!, id: \.self) { day in
                        NavigationLink(value: Route.day(day)) {
                            HistoryRow(day: day, inputs: model.inputs(for: day), scores: model.scores(for: day))
                        }
                        .listRowBackground(Theme.card)
                    }
                } header: {
                    Text(month.formatted(.dateTime.month(.wide).year()))
                        .font(.heading)
                        .foregroundStyle(Theme.text)
                        .textCase(nil)
                }
            }
        }
        .listStyle(.insetGrouped)
        .screen()
        .navigationTitle("History")
        .overlay {
            if model.days.isEmpty {
                ContentUnavailableView("No days yet", systemImage: "calendar",
                                       description: Text("Your Apple Health history appears here as it is read."))
            }
        }
    }
}

struct HistoryRow: View {
    var day: Date
    var inputs: DayInputs?
    var scores: DayScores?

    var body: some View {
        HStack(spacing: Theme.Space.m) {
            VStack(alignment: .leading, spacing: 2) {
                Text(day.formatted(.dateTime.weekday(.abbreviated))).font(.caption12).foregroundStyle(Theme.muted)
                Text(day.formatted(.dateTime.day())).font(.figure).foregroundStyle(Theme.text)
            }
            .frame(width: 40, alignment: .leading)

            column(scores?.recovery.map { Format.percent($0.score) }, "Recovery",
                   color: Theme.recovery(scores?.recovery?.band))
            column(scores.map { Format.strain($0.strain) }, "Strain", color: Theme.strain)
            column(inputs?.sleep.map { Format.hours($0.asleep) }, "Sleep", color: Theme.sleep)
        }
        .padding(.vertical, Theme.Space.xs)
    }

    private func column(_ value: String?, _ label: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Circle().fill(value == nil ? Theme.raised : color).frame(width: 6, height: 6)
                Text(value ?? "–").font(.body15.monospacedDigit()).foregroundStyle(Theme.text)
            }
            Text(label).font(.caption12).foregroundStyle(Theme.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
