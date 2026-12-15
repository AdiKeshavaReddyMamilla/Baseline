import BaselineCore
import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var profileChanged = false

    var body: some View {
        @Bindable var model = model
        Form {
            Section {
                Stepper(value: $model.profile.age, in: 13...100) {
                    LabeledContent("Age", value: "\(model.profile.age)")
                }
                Picker("Sex", selection: $model.profile.sex) {
                    Text("Female").tag(BiologicalSex.female)
                    Text("Male").tag(BiologicalSex.male)
                    Text("Not set").tag(BiologicalSex.other)
                }
                LabeledContent("Max heart rate") {
                    TextField("Estimated \(Int(208 - 0.7 * Double(model.profile.age)))",
                              value: $model.profile.maxHROverride, format: .number)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                }
                Stepper(value: $model.profile.baseSleepNeed, in: 6 * 3600...10 * 3600, step: 15 * 60) {
                    LabeledContent("Baseline sleep need", value: Format.hours(model.profile.baseSleepNeed))
                }
            } header: {
                Text("Profile")
            } footer: {
                Text("Age, sex and max heart rate set your heart-rate zones. Leave max heart rate empty to estimate it from age.")
            }

            Section {
                LabeledContent("Status") { SyncStatus() }
                LabeledContent("Days stored", value: "\(model.days.count)")
                if let first = model.days.last {
                    LabeledContent("History from", value: first.formatted(date: .abbreviated, time: .omitted))
                }
                Button("Read all history again") {
                    Task { await model.rebuild() }
                }
                if let error = model.lastError {
                    Text(error).font(.label).foregroundStyle(Theme.recoveryLow)
                }
            } header: {
                Text("Apple Health")
            } footer: {
                Text(profileChanged
                     ? "Strain uses your profile at the time each day was read. Read all history again to apply the new zones to past days."
                     : "Baseline updates the moment Apple Health receives new data, also in the background. To change what it can read, open Settings › Health › Data Access & Devices › Baseline.")
            }

            Section {
                NavigationLink("How scores work", value: Route.method)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.page)
        .navigationTitle("Settings")
        .onChange(of: model.profile) { profileChanged = true }
    }
}

struct MethodView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.l) {
                block("Recovery",
                      "Each morning, overnight HRV, resting heart rate, respiratory rate and last night's sleep performance are compared with your own previous 30 days. Each becomes a z-score: how many of your usual day-to-day swings it sits from normal. HRV carries half the weight, resting heart rate and sleep a fifth each, breathing a tenth. The weighted sum goes through a logistic curve, so an ordinary morning lands near 60% and only clearly unusual mornings reach the ends. 67% and above is green, 34–66% yellow, 33% and below red. The score appears after four mornings and is marked calibrating until there are fourteen.")
                block("Strain",
                      "Every heart-rate sample from Apple Watch is weighted by how far it sits into your heart-rate reserve (between resting and maximum), using Banister's training impulse, which counts hard minutes exponentially more than easy ones. Minutes under 30% of reserve are everyday life and do not count. The day's total maps onto 0–21 on a curve that flattens near the top, so the last few points take far more work than the first. Light is under 10, moderate 10–14, high 14–18, all out 18 and above.")
                block("Strain target",
                      "Recovery sets the range of strain that fits the day, from about 5–8 on a red morning to 15–18 on a high green one.")
                block("Sleep need",
                      "Your baseline need, plus about 4 minutes for every strain point above 8 yesterday, plus 30% of your average shortfall over the last three nights, minus yesterday's naps. Sleep performance is hours asleep divided by hours needed. Consistency compares bed and wake times over the last four nights.")
                block("Data",
                      "Apple Watch measures HRV as SDNN, so values are lower than RMSSD-based devices show and are only comparable with your own history. When several apps record the same night, the one with sleep stages is used and the others are ignored, so sleep is never counted twice.")
            }
            .padding(Theme.Space.l)
        }
        .screen()
        .navigationTitle("How scores work")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func block(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Text(title).font(.heading).foregroundStyle(Theme.text)
            Text(text).font(.body15).foregroundStyle(Theme.secondary).lineSpacing(3)
        }
        .card()
    }
}
