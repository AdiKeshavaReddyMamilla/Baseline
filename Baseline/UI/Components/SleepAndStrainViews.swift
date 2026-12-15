import BaselineCore
import SwiftUI

/// Sleep stages over the night, deeper stages drawn lower.
struct Hypnogram: View {
    var night: NightSleep

    private let lanes: [SleepStage] = [.awake, .rem, .core, .deep]

    private func lane(_ stage: SleepStage) -> Int {
        switch stage {
        case .awake, .inBed: 0
        case .rem: 1
        case .core, .asleepUnspecified: 2
        case .deep: 3
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            HStack(alignment: .top, spacing: Theme.Space.m) {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(lanes, id: \.self) { stage in
                        Text(stage.label)
                            .font(.caption12)
                            .foregroundStyle(Theme.muted)
                            .frame(height: 28)
                    }
                }
                GeometryReader { proxy in
                    let total = max(1, night.end.timeIntervalSince(night.start))
                    let laneHeight = proxy.size.height / CGFloat(lanes.count)
                    ZStack(alignment: .topLeading) {
                        ForEach(0..<lanes.count, id: \.self) { index in
                            Rectangle().fill(Theme.hairline).frame(height: 1)
                                .offset(y: laneHeight * CGFloat(index) + laneHeight / 2)
                        }
                        ForEach(Array(night.segments.enumerated()), id: \.offset) { _, segment in
                            let x = segment.start.timeIntervalSince(night.start) / total * proxy.size.width
                            let width = max(1.5, segment.duration / total * proxy.size.width)
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .fill(Theme.stage(segment.stage))
                                .frame(width: width, height: laneHeight - 10)
                                .offset(x: x, y: laneHeight * CGFloat(lane(segment.stage)) + 5)
                        }
                    }
                }
                .frame(height: 28 * CGFloat(lanes.count))
            }
            HStack {
                Text(Format.time(night.start))
                Spacer()
                Text(Format.time(night.end))
            }
            .font(.caption12)
            .foregroundStyle(Theme.muted)
            .padding(.leading, 52)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Sleep stages from \(Format.time(night.start)) to \(Format.time(night.end))")
    }
}

extension SleepStage {
    var label: String {
        switch self {
        case .inBed: "In bed"
        case .awake: "Awake"
        case .core: "Core"
        case .deep: "Deep"
        case .rem: "REM"
        case .asleepUnspecified: "Asleep"
        }
    }
}

/// One horizontal bar split by stage, with totals under it.
struct StageBreakdown: View {
    var night: NightSleep

    private struct Part: Identifiable {
        var stage: SleepStage
        var value: TimeInterval
        var id: SleepStage { stage }
    }

    private var parts: [Part] {
        night.hasStages
            ? [Part(stage: .awake, value: night.awake), Part(stage: .rem, value: night.rem),
               Part(stage: .core, value: night.core + night.unspecified), Part(stage: .deep, value: night.deep)]
            : [Part(stage: .awake, value: night.awake), Part(stage: .asleepUnspecified, value: night.asleep)]
    }

    var body: some View {
        let total = max(1, parts.reduce(0) { $0 + $1.value })
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            GeometryReader { proxy in
                HStack(spacing: 2) {
                    ForEach(parts) { part in
                        Theme.stage(part.stage)
                            .frame(width: max(0, (proxy.size.width - 6) * part.value / total))
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            }
            .frame(height: 8)

            HStack(alignment: .top) {
                ForEach(parts) { part in
                    let stage = part.stage
                    let value = part.value
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Circle().fill(Theme.stage(stage)).frame(width: 6, height: 6)
                            Text(stage.label).font(.caption12).foregroundStyle(Theme.muted)
                        }
                        Text(Format.hours(value)).font(.figure).foregroundStyle(Theme.text)
                        Text(Format.percent(value / total * 100)).font(.caption12).foregroundStyle(Theme.muted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }
}

/// Today's strain on the 0–21 scale with the band that suits today's recovery.
struct StrainTargetBar: View {
    var strain: Double
    var target: ClosedRange<Double>?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            GeometryReader { proxy in
                let w = proxy.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.raised)
                    if let target {
                        Capsule()
                            .strokeBorder(Theme.strain.opacity(0.6), lineWidth: 1)
                            .background(Capsule().fill(Theme.strain.opacity(0.14)))
                            .frame(width: w * (target.upperBound - target.lowerBound) / 21)
                            .offset(x: w * target.lowerBound / 21)
                    }
                    Capsule().fill(Theme.strain)
                        .frame(width: max(6, w * min(strain, 21) / 21))
                }
            }
            .frame(height: 8)
            HStack {
                Text("0")
                Spacer()
                if let target {
                    Text("Target \(Format.strain(target.lowerBound))–\(Format.strain(target.upperBound))")
                        .foregroundStyle(Theme.secondary)
                    Spacer()
                }
                Text("21")
            }
            .font(.caption12)
            .foregroundStyle(Theme.muted)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Strain \(Format.strain(strain)) of 21")
    }
}

/// Minutes in each heart-rate zone, as a short ranked list with thin bars.
struct ZoneBars: View {
    var minutes: [Double]

    private let names = ["Zone 1 · 50–60%", "Zone 2 · 60–70%", "Zone 3 · 70–80%", "Zone 4 · 80–90%", "Zone 5 · 90–100%"]

    var body: some View {
        let top = max(1, minutes.max() ?? 1)
        VStack(spacing: Theme.Space.m) {
            ForEach(Array(minutes.enumerated()).reversed(), id: \.offset) { index, value in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(names[safe: index] ?? "Zone \(index + 1)").font(.label).foregroundStyle(Theme.secondary)
                        Spacer()
                        Text(Format.duration(value * 60)).font(.caption12).foregroundStyle(Theme.text)
                    }
                    GeometryReader { proxy in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Theme.raised)
                            Capsule().fill(Theme.strain.opacity(0.35 + 0.13 * Double(index)))
                                .frame(width: proxy.size.width * value / top)
                        }
                    }
                    .frame(height: 4)
                }
            }
        }
    }
}

extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
