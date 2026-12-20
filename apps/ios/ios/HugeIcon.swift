import SwiftUI

/// A free Hugeicons glyph from `crates/icons`. The name is the one in
/// `icons.txt`; `cargo run -p icongen` writes the image set. The foreground
/// style tints it. The button or the text beside it carries the label.
struct HugeIcon: View {
    let name: String
    var size: CGFloat = 22

    init(_ name: String, size: CGFloat = 22) {
        self.name = name
        self.size = size
    }

    var body: some View {
        #if SWIFT_PACKAGE
        if let symbol = nativeNavigationSymbol {
            Image(systemName: symbol)
                .font(.system(size: size * 0.8, weight: .semibold))
                .frame(width: size, height: size)
                .accessibilityHidden(true)
        } else {
            Image(Self.asset(name), bundle: .module)
                .renderingMode(.template)
                .resizable()
                .frame(width: size, height: size)
                .accessibilityHidden(true)
        }
        #else
        Image(Self.asset(name), bundle: .main)
            .renderingMode(.template)
            .resizable()
            .frame(width: size, height: size)
            .accessibilityHidden(true)
        #endif
    }

    #if SWIFT_PACKAGE
    private var nativeNavigationSymbol: String? {
        switch name {
        case "close": "xmark"
        case "chevronLeft": "chevron.left"
        default: nil
        }
    }
    #endif

    /// `textVideo` becomes `icon_text_video`, as in `cutlass_icons::asset_name`.
    static func asset(_ name: String) -> String {
        var asset = "icon_"
        for character in name {
            if character.isUppercase {
                asset += "_" + character.lowercased()
            } else {
                asset.append(character)
            }

        }
        return asset
    }
}

#if SWIFT_PACKAGE
struct HostedNavigationIcon: View {
    let symbol: String

    var body: some View {
        let icon = Image(systemName: symbol)
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 44, height: 44)
            .accessibilityHidden(true)
        if #available(iOS 26.0, *) {
            icon.glassEffect(.regular.interactive(), in: Circle())
        } else {
            icon.background(Color.black.opacity(0.6), in: Circle())
        }
    }
}
#endif
