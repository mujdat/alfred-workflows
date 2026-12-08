import Foundation

private let tagPalette = [Tailwind.violet, Tailwind.sky, Tailwind.emerald, Tailwind.amber, Tailwind.rose, Tailwind.indigo]

func shades(forName name: String) -> TailwindShades {
    var sum = 0

    for scalar in name.lowercased().unicodeScalars {
        sum += Int(scalar.value)
    }

    return tagPalette[sum % tagPalette.count]
}

func shades(for prompt: Prompt) -> TailwindShades {
    prompt.tags.first.map(shades(forName:)) ?? Tailwind.slate
}
