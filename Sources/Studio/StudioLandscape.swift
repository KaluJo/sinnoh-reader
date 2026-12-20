import SwiftUI

extension Color {
    static let trail = Color(red: 0.08, green: 0.42, blue: 0.35)
    static let pine = Color(red: 0.055, green: 0.17, blue: 0.17)
    static let paper = Color(red: 0.973, green: 0.976, blue: 0.953)
    static let ink = Color(red: 0.09, green: 0.18, blue: 0.17)
    static let quiet = Color(red: 0.32, green: 0.40, blue: 0.38)
    static let mint = Color(red: 0.73, green: 0.92, blue: 0.77)
}

// A low-resolution panorama drawn on an integer grid. Keep the same viewbox
// for wide and narrow windows by clipping at the upper and lower edges.
struct StudioLandscape: View {
    var body: some View {
        Canvas { context, size in
            let scale = max(size.width / 320, size.height / 84)
            context.translateBy(x: (size.width - 320 * scale) / 2, y: (size.height - 84 * scale) / 2)
            context.scaleBy(x: scale, y: scale)
            func rect(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ color: Color) {
                context.fill(Path(CGRect(x: x, y: y, width: w, height: h)), with: .color(color), style: FillStyle(antialiased: false))
            }
            func shade(_ hex: Int) -> Color {
                Color(red: Double(hex >> 16) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
            }
            let sky = [0x99cdd2,0xb8ded2,0xd7e9ce,0xffe6b3,0xffd8a1]
            for (i, c) in sky.enumerated() { rect(0, i * 11, 320, 12, shade(c)) }
            for dy in -12...12 {
                let width = Int(sqrt(Double(150 - dy * dy)))
                rect(220 - width, 24 + dy, 2 * width + 1, 1, shade(0xfff8d6))
            }
            for (x, y, w) in [(32, 16, 39), (113, 11, 22), (181, 21, 14), (240, 16, 34)] {
                let white = shade(0xfff5dc)
                rect(x, y, w, 2, white)
                rect(x + w/4, y - 2, w/2, 2, white)
                rect(x + w/3, y - 4, w/4, 2, white)
            }
            func ridge(_ points: [(Int,Int)], _ top: Int, _ shadow: Int, _ snow: Bool = false) {
                for (a,b) in zip(points, points.dropFirst()) {
                    for x in stride(from: a.0, to: b.0, by: 2) {
                        let y = a.1 + (x - a.0) * (b.1 - a.1) / (b.0 - a.0)
                        rect(x, y, 2, 65 - y, shade(b.1 > a.1 ? top : shadow))
                        if snow && y < 29 && (x % 14) / 3 + y < 31 {
                            rect(x, y, 2, min(5, 31 - y), shade(b.1 > a.1 ? 0xfff2d6 : 0xd4e6d4))
                        }
                    }
                }
            }
            ridge([(0,33),(22,26),(42,34),(74,15),(90,29),(102,22),(126,37),(140,30),(172,44),
                   (192,33),(218,44),(260,21),(278,32),(304,23),(320,32)], 0x91bcb3, 0x729fa4, true)
            ridge([(0,32),(14,28),(48,41),(70,32),(86,41),(116,36),(164,52),(190,44),(212,48),
                   (256,35),(270,42),(304,31),(320,38)], 0x629e90, 0x528a87)
            rect(0, 53, 320, 27, shade(0x7bc4b0))
            for j in 0..<96 {
                let x = (j * 67) % 303
                rect(x, 54 + j * 17 % 21, 3 + j % 12, 1, shade(x > 196 && x < 227 ? 0xffe6ae : 0x9cdbc1))
            }
            func pine(_ x: Int, _ base: Int, _ h: Int, _ dark: Int, _ light: Int) {
                rect(x - 1, base-h, 2, h, shade(dark))
                for tier in 0..<4 {
                    let top = base - h + h * tier / 6
                    for dy in stride(from: 0, to: max(4,h/3), by: 2) {
                        let w = (dy + 1) * (tier + 3) / 10
                        rect(x - w, top + dy, 2*w + 1, 2, shade(dark))
                        rect(x, top + dy, w + 1, 2, shade(light))
                    }
                }
            }
            for i in 0..<31 {
                let x = i < 16 ? i * 7 : 224 + (i - 16)*7
                pine(x, 56, 11 + (i*13)%16, 0x316d61, 0x407e68)
            }
            rect(0,56,106,4,shade(0x4c8063))
            rect(231,55,89,5,shade(0x4c8063))
            for x in stride(from: 88, to: 240, by: 19) {
                rect(x, 52, 3, 15, shade(0x66554a))
                rect(x, 57, 5, 4, shade(0x775f50))
                rect(x, 51, 18, 1, shade(0x956948))
            }
            rect(82, 56, 164, 3, shade(0x6d5341))
            rect(82, 55, 164, 1, shade(0xe6af69))
            for x in stride(from: 0, to: 320, by: 2) {
                let y = 66 + Int(sin(Double(x)/22)*3) + min(6, (164-abs(164-x))/13)
                rect(x, y, 2, 84-y, shade(0x487951))
                rect(x, y, 2, 3, shade(0xa8c86e))
                if x % 14 == 0 { rect(x, y-1, 1, 2, shade(0xffd46e)) }
            }
            for (x,h) in [(4,68),(24,48),(13,60),(42,31),(286,37),(314,66),(299,54)] {
                pine(x, 79, h, 0x164640, 0x246051)
            }
            let fox = [
                "               R    R ", "               RR  RR ", " W            RRRRRRR ",
                " WW           RDRRRDR ", "  WR        RRRRWWWWW ", "  RRR    RRRRRRRRWWD  ",
                "   RRRRRRRRRRRRRWW    ", "    RRRRRRRRRRRRW     ", "      RRRRRRRRRR      ",
                "       DD     DD      "
            ]
            for (i, row) in fox.enumerated() {
                for (j, cell) in row.enumerated() where cell != " " {
                    let color = cell == "R" ? 0xed6428 : (cell == "D" ? 0x3f332c : 0xfff5d7)
                    rect(233 + j * 2, 56 + i * 2, 2, 2, shade(color))
                }
            }
        }
        .clipped()
        .accessibilityHidden(true)
    }
}
