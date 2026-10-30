// 从 packaging/icons/src/ 的 SVG 原图生成各平台的应用图标。在仓库根目录、Mac 上运行：
//
//   swift packaging/icons/make_icons.swift
//
// 为什么自己生成：2026-10-30 设计交付的 PNG / ICO 是用一个不支持渐变的工具导出的，金色填充全丢了、
// 只剩描边，安卓前景层还带着黑色方底（docs/图标设计背景说明.md 第十一节）。SVG 原图是好的，
// 用 macOS 自带的 SVG 渲染（NSImage）重新出图，以后改图标只要换 src/ 里的 SVG 再跑一次。
//
// 原图（设计交付，1024 / 256 画布，不带圆角，平台各自加形状）：
//   embyjav.svg / embyjav-small.svg        主应用：卷成开口的胶片
//   embyjav-vr.svg / embyjav-vr-small.svg  EmbyJav VR：闭合的胶片环
// small 是 16–32 像素用的简化版（去掉齿孔和高光，小图上才认得出）。

import AppKit

let root = FileManager.default.currentDirectoryPath
let src = "\(root)/packaging/icons/src"
let tmp = NSTemporaryDirectory() + "embyjav_icons"
try? FileManager.default.createDirectory(atPath: tmp, withIntermediateDirectories: true)

func read(_ name: String) -> String {
  try! String(contentsOfFile: "\(src)/\(name)", encoding: .utf8)
}

/// 外形：整块方形 / 圆角方形（Windows、安卓旧版）/ 苹果模板（1024 里 824 的圆角方形，四周留边）。
enum Shape { case square, rounded, mac }

func render(_ svg: String, size: Int, shape: Shape = .square, to path: String) {
  let file = "\(tmp)/\(UUID().uuidString).svg"
  try! svg.write(toFile: file, atomically: true, encoding: .utf8)
  let image = NSImage(contentsOf: URL(fileURLWithPath: file))!
  let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
    samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
    bytesPerRow: 0, bitsPerPixel: 0)!
  let s = CGFloat(size)
  NSGraphicsContext.saveGraphicsState()
  NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
  NSGraphicsContext.current!.imageInterpolation = .high
  var rect = NSRect(x: 0, y: 0, width: s, height: s)
  switch shape {
  case .square:
    break
  case .rounded:
    NSBezierPath(roundedRect: rect, xRadius: s * 0.22, yRadius: s * 0.22).addClip()
  case .mac:
    // Apple 的 macOS 图标模板：1024 画布里 824×824、圆角约 185 的圆角方形，四周各留 100
    rect = rect.insetBy(dx: s * 100 / 1024, dy: s * 100 / 1024)
    NSBezierPath(roundedRect: rect, xRadius: s * 185 / 1024, yRadius: s * 185 / 1024).addClip()
  }
  image.draw(in: rect)
  NSGraphicsContext.restoreGraphicsState()
  try! FileManager.default.createDirectory(
    atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
  try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}

/// 去掉背景那一层，只留主体，并把主体缩放、挪到画布中间：安卓自适应图标的前景层要透明，
/// 主体要在 108dp 画布中间 72dp 的安全区里（四周会被裁成圆形、圆角方形）。
/// [bbox] 是主体在原图里的范围（中心 x、中心 y、宽），[fill] 是缩放后占画布宽度的比例。
func markOnly(_ svg: String, background: String, canvas: Double, bbox: (Double, Double, Double),
              fill: Double, recolor: Bool = false) -> String {
  var s = svg.replacingOccurrences(of: background, with: "")
  if recolor {
    // 单色版（安卓 13 的主题图标）：系统只看形状，统一画成白色
    s = s.replacingOccurrences(of: "url(#g)", with: "#ffffff")
  }
  let k = fill * canvas / bbox.2
  let open = "<g transform=\"translate(\(canvas / 2) \(canvas / 2)) scale(\(k)) translate(\(-bbox.0) \(-bbox.1))\">"
  s = s.replacingOccurrences(of: "</defs>", with: "</defs>\(open)")
  s = s.replacingOccurrences(of: "</svg>", with: "</g></svg>")
  return s
}

/// 只留背景那一层（安卓自适应图标的背景层）。
func backgroundOnly(_ svg: String, background: String) -> String {
  let defsEnd = svg.range(of: "</defs>")!.upperBound
  return String(svg[..<defsEnd]) + background + "</svg>"
}

/// 把几张 PNG 拼成 .ico（每层直接存 PNG，Windows Vista 起都认）。
func writeIco(_ pngs: [(Int, String)], to path: String) {
  var data = Data()
  func u16(_ v: Int) { var x = UInt16(v).littleEndian; data.append(Data(bytes: &x, count: 2)) }
  func u32(_ v: Int) { var x = UInt32(v).littleEndian; data.append(Data(bytes: &x, count: 4)) }
  let blobs = pngs.map { try! Data(contentsOf: URL(fileURLWithPath: $0.1)) }
  u16(0); u16(1); u16(pngs.count)
  var offset = 6 + 16 * pngs.count
  for (i, (size, _)) in pngs.enumerated() {
    data.append(UInt8(size >= 256 ? 0 : size)); data.append(UInt8(size >= 256 ? 0 : size))
    data.append(0); data.append(0)
    u16(1); u16(32); u32(blobs[i].count); u32(offset)
    offset += blobs[i].count
  }
  for b in blobs { data.append(b) }
  try! data.write(to: URL(fileURLWithPath: path))
}

/// 一套安卓图标：旧版 ic_launcher（圆角方形）+ 自适应图标三层 + anydpi-v26 的 xml。
func android(res: String, big: String, small: String, bigBg: String, smallBg: String,
             bigBox: (Double, Double, Double), smallBox: (Double, Double, Double)) {
  let densities = [("mdpi", 1.0), ("hdpi", 1.5), ("xhdpi", 2.0), ("xxhdpi", 3.0), ("xxxhdpi", 4.0)]
  let fg = markOnly(big, background: bigBg, canvas: 1024, bbox: bigBox, fill: 0.58)
  let bg = backgroundOnly(big, background: bigBg)
  let mono = markOnly(small, background: smallBg, canvas: 256, bbox: smallBox, fill: 0.46, recolor: true)
  for (name, scale) in densities {
    let dir = "\(res)/mipmap-\(name)"
    render(big, size: Int(48 * scale), shape: .rounded, to: "\(dir)/ic_launcher.png")
    let layer = Int(108 * scale)
    render(fg, size: layer, to: "\(dir)/ic_launcher_foreground.png")
    render(bg, size: layer, to: "\(dir)/ic_launcher_background.png")
    render(mono, size: layer, to: "\(dir)/ic_launcher_monochrome.png")
  }
  let xml = """
    <?xml version="1.0" encoding="utf-8"?>
    <!-- 由 packaging/icons/make_icons.swift 生成，别手改 -->
    <adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
        <background android:drawable="@mipmap/ic_launcher_background" />
        <foreground android:drawable="@mipmap/ic_launcher_foreground" />
        <monochrome android:drawable="@mipmap/ic_launcher_monochrome" />
    </adaptive-icon>

    """
  try! FileManager.default.createDirectory(atPath: "\(res)/mipmap-anydpi-v26", withIntermediateDirectories: true)
  try! xml.write(toFile: "\(res)/mipmap-anydpi-v26/ic_launcher.xml", atomically: true, encoding: .utf8)
}

let main = read("embyjav.svg"), mainSmall = read("embyjav-small.svg")
let vr = read("embyjav-vr.svg"), vrSmall = read("embyjav-vr-small.svg")
let bigBg = "<rect width=\"1024\" height=\"1024\" fill=\"url(#b)\"/>"
let smallBg = "<rect width=\"256\" height=\"256\" fill=\"#090909\"/>"

// ---- macOS（client/macos/.../AppIcon.appiconset，文件名照 Contents.json）
let mac = "\(root)/client/macos/Runner/Assets.xcassets/AppIcon.appiconset"
for size in [16, 32, 64, 128, 256, 512, 1024] {
  render(size <= 32 ? mainSmall : main, size: size, shape: .mac, to: "\(mac)/app_icon_\(size).png")
}

// ---- Windows（客户端程序和安装程序共用这个 .ico）
var layers: [(Int, String)] = []
for size in [16, 24, 32, 48, 64, 128, 256] {
  let png = "\(tmp)/win_\(size).png"
  render(size <= 32 ? mainSmall : main, size: size, shape: .rounded, to: png)
  layers.append((size, png))
}
writeIco(layers, to: "\(root)/client/windows/runner/resources/app_icon.ico")

// ---- 安卓：EmbyJav（手机和 Quest 平面窗口），EmbyJav VR（quest_player）
// 主体范围是对着原图的路径量的：主应用的 C 形约 x 164–874、y 283–875；VR 的环约 x 130–894、y 158–847
android(res: "\(root)/client/android/app/src/main/res", big: main, small: mainSmall,
        bigBg: bigBg, smallBg: smallBg, bigBox: (519, 579, 710), smallBox: (134, 151, 200))
android(res: "\(root)/quest_player/app/src/main/res", big: vr, small: vrSmall,
        bigBg: bigBg, smallBg: smallBg, bigBox: (512, 502, 764), smallBox: (130, 135, 196))

// ---- 预览：大图和小图各一张，方便看（不进安装包）
let preview = "\(root)/packaging/icons/preview"
render(main, size: 512, shape: .mac, to: "\(preview)/embyjav-mac.png")
render(vr, size: 512, shape: .mac, to: "\(preview)/embyjav-vr-mac.png")
print("图标已生成")
