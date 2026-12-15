import SwiftUI

enum Route: Hashable {
    case recovery(Date)
    case sleep(Date)
    case strain(Date)
    case day(Date)
    case method
}

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.hasRequestedAccess {
            TabView {
                Tab("Overview", systemImage: "circle.dotted.circle") {
                    NavigationStack { OverviewView().withRoutes() }
                }
                Tab("Trends", systemImage: "chart.xyaxis.line") {
                    NavigationStack { TrendsView().withRoutes() }
                }
                Tab("History", systemImage: "calendar") {
                    NavigationStack { HistoryView().withRoutes() }
                }
                Tab("Settings", systemImage: "gearshape") {
                    NavigationStack { SettingsView().withRoutes() }
                }
            }
            .tabViewStyle(.sidebarAdaptable)
        } else {
            ConnectView()
        }
    }
}

extension View {
    func withRoutes() -> some View {
        navigationDestination(for: Route.self) { route in
            switch route {
            case .recovery(let day): RecoveryDetailView(day: day)
            case .sleep(let day): SleepDetailView(day: day)
            case .strain(let day): StrainDetailView(day: day)
            case .day(let day): OverviewView(initialDay: day, isPinned: true)
            case .method: MethodView()
            }
        }
    }
}

/// First run: one screen that explains what is read and asks for access.
struct ConnectView: View {
    @Environment(AppModel.self) private var model
    @State private var working = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer()
            HStack(spacing: Theme.Space.m) {
                ScoreDial(fraction: 0.72, color: Theme.recoveryHigh, figure: "", title: "")
                    .frame(width: 44, height: 44)
                Text("Baseline").font(.screenTitle).foregroundStyle(Theme.text)
            }
            .padding(.bottom, Theme.Space.xl)

            Text("Recovery, strain and sleep from your Apple Watch")
                .font(.system(size: 30, weight: .medium))
                .foregroundStyle(Theme.text)
                .padding(.bottom, Theme.Space.m)
            Text("Baseline reads heart rate, HRV, resting heart rate, breathing rate, blood oxygen, wrist temperature, sleep and workouts from Apple Health, and compares each morning with your own last 30 days. Everything stays on this device.")
                .font(.body15)
                .foregroundStyle(Theme.secondary)
                .lineSpacing(3)

            Spacer()

            Button {
                working = true
                Task {
                    await model.requestAccess()
                    working = false
                }
            } label: {
                HStack {
                    if working { ProgressView().tint(Theme.page) }
                    Text("Connect Apple Health")
                }
                .font(.heading)
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .foregroundStyle(Theme.page)
                .background(Theme.text, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .disabled(working)
            .padding(.bottom, Theme.Space.m)

            Text("You choose what to share on the next screen. Nothing is written to Apple Health.")
                .font(.label)
                .foregroundStyle(Theme.muted)
                .frame(maxWidth: .infinity)
                .multilineTextAlignment(.center)
        }
        .padding(Theme.Space.xl)
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.page)
    }
}
