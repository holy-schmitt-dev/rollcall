import SwiftUI
import NetworkMapCore

/// A colour as plain numbers, so two can be mixed while a screen fades.
struct RGB: Sendable, Equatable {
    var r, g, b: Double

    init(_ hex: UInt32) {
        r = Double((hex >> 16) & 0xFF) / 255
        g = Double((hex >> 8) & 0xFF) / 255
        b = Double(hex & 0xFF) / 255
    }

    init(r: Double, g: Double, b: Double) {
        self.r = r
        self.g = g
        self.b = b
    }

    func mixed(_ other: RGB, _ amount: Double) -> RGB {
        let t = min(max(amount, 0), 1)
        return RGB(r: r + (other.r - r) * t, g: g + (other.g - g) * t, b: b + (other.b - b) * t)
    }

    var color: Color { Color(.sRGB, red: r, green: g, blue: b, opacity: 1) }
}

/// The three tones of one material: lit from above, half lit, in shadow.
struct Tones: Sendable {
    var top, left, right: RGB

    init(_ top: UInt32, _ left: UInt32, _ right: UInt32) {
        self.top = RGB(top)
        self.left = RGB(left)
        self.right = RGB(right)
    }

    func mixed(_ other: Tones, _ amount: Double) -> Tones {
        var result = self
        result.top = top.mixed(other.top, amount)
        result.left = left.mixed(other.left, amount)
        result.right = right.mixed(other.right, amount)
        return result
    }
}

/// Every colour the desk is drawn in. The machines are the same cream in both appearances; the ground changes.
struct DeskPalette: Sendable {
    var cream = Tones(0xF6EBD8, 0xD3BE98, 0xEADDBF)
    var tan = Tones(0xD3BE98, 0xB9A27A, 0xC9B48C)
    var gold = Tones(0xF3B632, 0xC98A1E, 0xE0A52E)
    var mint = Tones(0xBFE3CF, 0x8FBFA4, 0xA9D2BA)
    var paper = Tones(0xFFFFFF, 0xD9D4C7, 0xECE8DD)
    var lampOff = Tones(0xCFC6B0, 0xA89C80, 0xBDB298)
    var dark: Tones
    var tray: Tones
    var slab: Tones
    var plate: Tones

    var ink: RGB
    var label: RGB
    var screen = RGB(0x2BD98C)
    var screenHot = RGB(0xC9FFE4)
    var screenOff: RGB
    var screenInk = RGB(0x1B7F4E)
    var screenInkOff: RGB
    var lightOff: RGB
    var navy = RGB(0x262238)
    var navySoft = RGB(0x3A3550)
    var goldFlat = RGB(0xF3B632)
    var tanFlat = RGB(0xD3BE98)
    /// What a machine's colours drift towards while its device is not answering.
    var dull: RGB
    var tagFill: RGB
    var tagText: RGB
    /// On the dark ground, screens and lights throw a glow.
    var glows: Bool

    static let light = DeskPalette(
        dark: Tones(0x3A3550, 0x262238, 0x302B45), tray: Tones(0xEFE6D2, 0xD3BE98, 0xEADDBF),
        slab: Tones(0xD3BE98, 0xB9A27A, 0xC9B48C), plate: Tones(0x7B5BFF, 0x4A33B8, 0x5B3FD9),
        ink: RGB(0x1E1B3A), label: RGB(0x57534A), screenOff: RGB(0x3A3550), screenInkOff: RGB(0x4B4664),
        lightOff: RGB(0x8E8873), dull: RGB(0x9C937F), tagFill: RGB(0x1E1B3A), tagText: RGB(0xF6EBD8), glows: false)

    static let dark = DeskPalette(
        dark: Tones(0x4A4568, 0x2E2A48, 0x3A3558), tray: Tones(0x2F2B55, 0x1D1A3B, 0x262349),
        slab: Tones(0x211E41, 0x14122A, 0x1A1835), plate: Tones(0xA493FF, 0x6C5BD0, 0x8473EA),
        ink: RGB(0x14122A), label: RGB(0xB7AE98), screenOff: RGB(0x2A2740), screenInkOff: RGB(0x3D395A),
        lightOff: RGB(0x6F6A5A), dull: RGB(0x2A2650), tagFill: RGB(0xF6EBD8), tagText: RGB(0x1E1B3A), glows: true)

    func tones(_ material: DeskMaterial, lit: Double) -> Tones {
        switch material {
        case .cream: cream
        case .tan: tan
        case .tray: tray
        case .dark: dark
        case .gold: gold
        case .mint: mint
        case .paper: paper
        case .plate: plate
        case .slab: slab
        case .lamp: lampOff.mixed(gold, lit)
        }
    }

    /// `lit` runs from 0 (the device is not answering) to 1; `glow` above 1 is the flash of an answer.
    func color(_ paint: Mark.Paint, lit: Double, glow: Double) -> RGB {
        switch paint {
        case .screen: screenOff.mixed(screen, lit).mixed(screenHot, (glow - 1) * 0.9 * lit)
        case .light: lightOff.mixed(screen, lit * min(glow, 1)).mixed(screenHot, (glow - 1) * 0.9 * lit)
        case .screenInk: screenInkOff.mixed(screenInk, lit)
        case .ink: RGB(0x1E1B3A)
        case .navy: navy
        case .navySoft: navySoft
        case .gold: goldFlat
        case .tan: tanFlat
        }
    }
}
