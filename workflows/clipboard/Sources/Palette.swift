import Foundation

extension Kind {
    var shades: TailwindShades {
        switch self {
        case .text: Tailwind.amber
        case .color: Tailwind.slate
        case .link: Tailwind.sky
        case .code: Tailwind.violet
        case .file: Tailwind.orange
        case .image: Tailwind.rose
        }
    }
}

var pinColor: String { Tailwind.amber.glyph }
