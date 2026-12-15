import SwiftUI

/// A ring that fills toward a score, with the figure in its centre.
struct ScoreDial: View {
    var fraction: Double?
    var color: Color
    var figure: String
    var unit: String?
    var title: String
    var lineWidth: CGFloat = 8
    var figureFont: Font = .figure

    @State private var shown = 0.0

    var body: some View {
        VStack(spacing: Theme.Space.s) {
            ZStack {
                Circle()
                    .stroke(Theme.raised, lineWidth: lineWidth)
                Circle()
                    .trim(from: 0, to: shown)
                    .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                HStack(alignment: .firstTextBaseline, spacing: 1) {
                    Text(fraction == nil ? "–" : figure)
                        .font(figureFont)
                        .foregroundStyle(Theme.text)
                        .contentTransition(.numericText())
                    if let unit, fraction != nil {
                        Text(unit).font(.label).foregroundStyle(Theme.secondary)
                    }
                }
            }
            .padding(lineWidth / 2)
            .aspectRatio(1, contentMode: .fit)

            Text(title)
                .font(.label)
                .foregroundStyle(Theme.secondary)
        }
        .onAppear { withAnimation(Theme.ease.delay(0.05)) { shown = fraction ?? 0 } }
        .onChange(of: fraction) { _, value in withAnimation(Theme.ease) { shown = value ?? 0 } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(fraction == nil ? "No data" : "\(figure)\(unit ?? "")")
    }
}
