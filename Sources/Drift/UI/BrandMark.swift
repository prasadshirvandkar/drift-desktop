import SwiftUI

/// Drift's mark (brand/drift-icon.svg, the app icon), as PNGs in resources/brand:
/// the colour mark and a greyscale one.
struct BrandMark: View {
    var size: CGFloat = 48
    var mono = false

    private static let colour: NSImage? = load("drift-mark@2x")
    private static let monoImage: NSImage? = load("drift-mark-mono")

    private static func load(_ name: String) -> NSImage? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "brand") else { return nil }
        return NSImage(contentsOf: url)
    }

    var body: some View {
        if let img = mono ? BrandMark.monoImage : BrandMark.colour {
            Image(nsImage: img)
                .resizable()
                .interpolation(.high)
                .frame(width: size, height: size)
                .accessibilityLabel("Drift")
        }
    }
}
