# Liquid Glass Dock（液态玻璃 Dock Demo）

一个用 SwiftUI + Metal 手写的 iOS「液态玻璃」Dock 演示。不依赖 iOS 26 SDK，在 iOS 16+ 真机上用 Metal 片元着色器实时渲染出边缘折射、色散、变半径模糊、法线高光与触摸响应；在 iOS 26+ 系统上还可以一键切换到系统 `UIGlassEffect` 材质做对比。

## 效果与操作

- 底部悬浮胶囊 Dock：SDF 圆角矩形 → 边缘折射位移、R/G/B 色散、变半径模糊、饱和度/亮度提升、染色、法线镜面高光、内描边亮线、外投影。
- 背景：Metal 程序化流体壁纸 + 可滚动的图标网格，会从 Dock 后面穿过并被折射/放大/模糊。
- 手势：上下拖动画面滚动背景；在 Dock 上滑动能看到折射中心和高光跟随手指；倾斜手机会让高光方向随重力变化。
- 右上角滑杆按钮打开参数面板：折射强度、折射带宽度、模糊、色散、饱和度、亮度、染色、自动滚动；iOS 26+ 多一个「iOS 26 系统材质」开关。

## 文件

- `LiquidGlassDock/App.swift` — App 入口
- `LiquidGlassDock/Settings.swift` — 可调参数 `RenderSettings` 与 Dock 几何 `DockMetrics`
- `LiquidGlassDock/Renderer.swift` — Metal 渲染器（场景 Pass → mipmap 生成 → 合成 Pass）、MSL 着色器源码、触摸与陀螺仪
- `LiquidGlassDock/UI.swift` — SwiftUI 界面、Dock 图标、参数面板、iOS 26 系统材质包装
- `LiquidGlassDock/Info.plist`、`LiquidGlassDock/Assets.xcassets`
- `LiquidGlassDock.xcodeproj` — 由 `tools/gen_pbxproj.js` 生成
- `build.sh` — macOS 上一键构建未签名 IPA
- `.github/workflows/build.yml` — GitHub Actions 自动构建并上传 IPA 产物

## 构建

macOS 上（Xcode 15+）：

```bash
chmod +x build.sh && ./build.sh
# 产物：LiquidGlassDock-unsigned.ipa
```

或用 GitHub Actions：推送后自动构建，在 Actions 页下载 `LiquidGlassDock-unsigned-ipa` 产物。

未签名 IPA 需要自签工具（AltStore / Sideloadly / TrollStore / ESign 等）安装。
