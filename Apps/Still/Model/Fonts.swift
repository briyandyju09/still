import Foundation
import CoreText
import UIKit

/// Registers bundled fonts at runtime in case UIAppFonts didn't (belt and braces for the
/// widget extension, where UIAppFonts support has been flaky across iOS versions).
enum StillFonts {
    static func register() {
        guard UIFont(name: "Anton-Regular", size: 12) == nil,
              let url = Bundle.main.url(forResource: "Anton-Regular", withExtension: "ttf") else { return }
        CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
    }
}
