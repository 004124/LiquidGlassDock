import SwiftUI
import Foundation

final class RenderSettings: ObservableObject {
    @Published var refraction: Float = 20
    @Published var edge: Float = 30
    @Published var blur: Float = 3.2
    @Published var saturation: Float = 1.38
    @Published var brightness: Float = 1.10
    @Published var dispersion: Float = 0.20
    @Published var tintStrength: Float = 0.12
    @Published var autoScroll: Bool = true
    @Published var scrollSpeed: Float = 1.0
    @Published var useSystemGlass: Bool = false
}

enum DockMetrics {
    static let iconSize: CGFloat = 58
    static let iconSpacing: CGFloat = 16
    static let iconCount = 4
    static let height: CGFloat = 92
    static let bottomGap: CGFloat = 16
    static let sideMargin: CGFloat = 16

    static var systemGlassAvailable: Bool {
        NSClassFromString("UIGlassEffect") != nil
    }

    static func width(for boundsWidth: CGFloat) -> CGFloat {
        let content = CGFloat(iconCount) * iconSize + CGFloat(iconCount - 1) * iconSpacing + 44
        return min(max(boundsWidth - sideMargin * 2, 200), content)
    }

    static func rect(in bounds: CGRect, safeBottom: CGFloat) -> CGRect {
        let w = width(for: bounds.width)
        let h = height
        return CGRect(x: (bounds.width - w) / 2,
                      y: bounds.height - safeBottom - bottomGap - h,
                      width: w,
                      height: h)
    }
}
