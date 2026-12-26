import SwiftUI
import UIKit

struct ContentView: View {
    @StateObject private var settings = RenderSettings()
    @State private var showPanel = false

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let dockW = DockMetrics.width(for: w)
            let dockCY = h - DockMetrics.bottomGap - DockMetrics.height / 2

            ZStack(alignment: .topLeading) {
                DockMetalView(settings: settings, safeBottom: geo.safeAreaInsets.bottom)
                    .ignoresSafeArea()

                if settings.useSystemGlass && DockMetrics.systemGlassAvailable {
                    SystemGlassView()
                        .frame(width: dockW, height: DockMetrics.height)
                        .position(x: w / 2, y: dockCY)
                        .allowsHitTesting(false)
                }

                DockIcons()
                    .frame(width: dockW, height: DockMetrics.height)
                    .position(x: w / 2, y: dockCY)
                    .allowsHitTesting(false)

                VStack(alignment: .leading, spacing: 5) {
                    Text("Liquid Glass Dock")
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                    Text("上下拖动背景 · 在 Dock 上滑动高光 · 倾斜手机")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.75))
                }
                .padding(.leading, 20)
                .padding(.top, 14)

                Button {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.82)) {
                        showPanel.toggle()
                    }
                } label: {
                    Image(systemName: showPanel ? "xmark" : "slider.horizontal.3")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(.ultraThinMaterial, in: Circle())
                }
                .position(x: w - 38, y: 36)

                if showPanel {
                    SettingsPanel(settings: settings)
                        .frame(width: min(302, w - 32))
                        .position(x: w / 2, y: h * 0.40)
                        .transition(.opacity.combined(with: .scale(scale: 0.96)))
                }
            }
            .frame(width: w, height: h)
        }
        .background(Color.black.ignoresSafeArea())
        .statusBarHidden(true)
    }
}

struct DockIcons: View {
    private let items: [(String, [Color])] = [
        ("phone.fill", [Color(red: 0.30, green: 0.82, blue: 0.40), Color(red: 0.12, green: 0.62, blue: 0.25)]),
        ("message.fill", [Color(red: 0.20, green: 0.60, blue: 1.00), Color(red: 0.07, green: 0.36, blue: 0.88)]),
        ("safari.fill", [Color(red: 0.32, green: 0.78, blue: 1.00), Color(red: 0.10, green: 0.42, blue: 0.94)]),
        ("music.note", [Color(red: 1.00, green: 0.38, blue: 0.48), Color(red: 0.86, green: 0.14, blue: 0.36)])
    ]

    var body: some View {
        HStack(spacing: DockMetrics.iconSpacing) {
            ForEach(0..<items.count, id: \.self) { i in
                ZStack {
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .fill(LinearGradient(colors: items[i].1, startPoint: .top, endPoint: .bottom))
                    Image(systemName: items[i].0)
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .frame(width: DockMetrics.iconSize, height: DockMetrics.iconSize)
                .shadow(color: .black.opacity(0.28), radius: 5, x: 0, y: 3)
            }
        }
    }
}

struct SettingsPanel: View {
    @ObservedObject var settings: RenderSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("玻璃参数")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)
            slider("折射", $settings.refraction, 0, 44)
            slider("折射带", $settings.edge, 8, 64)
            slider("模糊", $settings.blur, 0.5, 5.5)
            slider("色散", $settings.dispersion, 0, 0.5)
            slider("饱和度", $settings.saturation, 0.8, 2.0)
            slider("亮度", $settings.brightness, 0.8, 1.4)
            slider("染色", $settings.tintStrength, 0, 0.4)
            Toggle("自动滚动", isOn: $settings.autoScroll)
                .font(.system(size: 13))
                .tint(.cyan)
            if DockMetrics.systemGlassAvailable {
                Toggle("iOS 26 系统材质", isOn: $settings.useSystemGlass)
                    .font(.system(size: 13))
                    .tint(.cyan)
            } else {
                Text("系统液态玻璃材质需要 iOS 26+，当前用 Metal 复刻")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.6))
            }
        }
        .padding(16)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(Color.white.opacity(0.18), lineWidth: 0.5)
        )
    }

    private func slider(_ title: String, _ value: Binding<Float>, _ lo: Float, _ hi: Float) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack {
                Text(title)
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.9))
                Spacer()
                Text(String(format: "%.2f", value.wrappedValue))
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.65))
            }
            Slider(value: value, in: lo...hi)
                .tint(.cyan)
        }
    }
}

struct SystemGlassView: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        let container = UIView()
        container.backgroundColor = .clear
        let effectView = UIVisualEffectView()
        effectView.translatesAutoresizingMaskIntoConstraints = false
        effectView.clipsToBounds = true
        effectView.layer.cornerRadius = DockMetrics.height / 2
        effectView.layer.cornerCurve = .continuous
        if let cls = NSClassFromString("UIGlassEffect") as? NSObject.Type {
            let effect = cls.init()
            if effect.responds(to: NSSelectorFromString("setInteractive:")) {
                effect.setValue(true, forKey: "interactive")
            }
            if let visual = effect as? UIVisualEffect {
                effectView.effect = visual
            }
        }
        container.addSubview(effectView)
        NSLayoutConstraint.activate([
            effectView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            effectView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            effectView.topAnchor.constraint(equalTo: container.topAnchor),
            effectView.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])
        return container
    }

    func updateUIView(_ uiView: UIView, context: Context) {}
}
