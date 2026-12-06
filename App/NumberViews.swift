// The big, thin numbers inside dials and at the start of rows, with their units.
import SwiftUI

/// The sizes of the big, thin numbers inside dials and at the start of rows.
enum NumberSize {
    case dial, row, sheet
    var number: CGFloat { switch self { case .dial: 40; case .row: 21; case .sheet: 30 } }
    var unit: CGFloat { switch self { case .dial: 15; case .row: 13; case .sheet: 14 } }
    /// Sky: one step heavier (hairline digits break up over a photo and its glass).
    var weight: PWeight {
        if Palette.isGlass { return self == .row ? .regular : .light }
        switch self { case .dial, .sheet: return .extraLight; case .row: return .light }
    }
}

/// "8 hr", "45 min" or "1 hr" + "30 min" under it: a big thin number with its unit small beside it (the prototype's
/// bigDur). Hours and minutes are words of their own, so Korean reads "8 시간".
struct DurationNumber: View {
    let minutes: Int
    var size: NumberSize = .dial
    var color: Color = Palette.ink
    /// One line ("1 hr 30 min") instead of the minutes under the hours.
    var oneLine = false

    var body: some View {
        let h = minutes / 60, m = minutes % 60
        if minutes < 60 {
            NumberUnit(number: "\(minutes)", unit: String(localized: "min"), size: size, color: color)
        } else if oneLine || m == 0 {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                NumberUnit(number: "\(h)", unit: String(localized: "hr"), size: size, color: color)
                if m > 0 { NumberUnit(number: "\(m)", unit: String(localized: "min"), size: size, color: color) }
            }
        } else {
            VStack(spacing: 0) {
                NumberUnit(number: "\(h)", unit: String(localized: "hr"), size: size, color: color)
                Text("\(m) min").font(.display(size == .dial ? 18 : 15, .light, .body)).monospacedDigit().foregroundStyle(color).onSky()
            }
        }
    }
}

/// A number with a small unit after it ("150 m", "7 days").
struct NumberUnit: View {
    let number: String
    let unit: String
    var size: NumberSize = .dial
    var color: Color = Palette.ink

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(verbatim: number)
                .font(.display(size.number, size.weight, .largeTitle))
                .monospacedDigit()
                .tracking(-0.5)
                .foregroundStyle(color)
                .onSky()
            Text(verbatim: unit)
                .font(.p(size.unit, .regular, .footnote))
                .foregroundStyle(size == .row ? color : Palette.muted)
                .onSky()
                .padding(.trailing, 4)
        }
        .lineLimit(1)
        .fixedSize()
    }
}
