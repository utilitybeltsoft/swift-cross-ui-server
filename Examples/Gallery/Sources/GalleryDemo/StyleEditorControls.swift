import SwiftCrossUI
import ServerBackend

enum EditorFontWeight: String, CaseIterable, Codable, CustomStringConvertible {
    case regular = "Regular"
    case medium = "Medium"
    case semibold = "Semibold"
    case bold = "Bold"

    var description: String { rawValue }

    var fontWeight: Font.Weight {
        switch self {
            case .regular: .regular
            case .medium: .medium
            case .semibold: .semibold
            case .bold: .bold
        }
    }
}

struct EditorSlider: View {
    let title: String
    @Binding var value: Int
    let limits: ClosedRange<Int>
    var body: some View {
        HStack(spacing: 10) {
            Text(title)
            Slider(value: $value, in: limits).webControlLabel(title)
            Text("\(value) px")
        }
    }
}
