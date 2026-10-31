// 从 packaging/icons/src/ 的 1024 原图生成各平台的应用图标和界面字标。在仓库根目录、Mac 上运行：
//
//   swift packaging/icons/make_icons.swift
//
// 原图（2026-10-31 设计交付的「金属胶片」第二版，docs/图标设计背景说明.md 第十二节）：
//   embyjav.png     主应用：斜着卷起、右下角开口的香槟金胶片
//   embyjav-vr.png  EmbyJav VR：前后交叠、闭合的胶片环
//
// 为什么不直接用交付包里的各尺寸文件：交付的每张图都是「圆角方块 + 四周深色底」画成的不透明方图，
// 安卓前景层也是整张缩小（不透明）、单色层是阈值抠的、带着方块的边。直接用的话 Mac / Windows 四角发黑、
// 安卓变成方块里套方块。金属质感只有位图（交付的 SVG 只是引用 PNG 的壳），所以只拿 1024 原图，
// 裁掉它自己画的方块边，按各平台的形状重新加圆角、透明角和金色细边。以后换图标：换 src/ 的两张图，
// 量一下下面 Art 里的几个框，再跑一次。

import AppKit

let root = FileManager.default.currentDirectoryPath
let src = "\(root)/packaging/icons/src"

/// 一张原图和在它上面量出来的两个框（像素，左上角为原点）。
struct Art {
  let image: CGImage
  /// 原图圆角方块的内部（不含它画的边）。原图的方块不是正方形，所以不直接裁方块，
  /// 而是把内部整块缩小、四周羽化，铺在同样墨黑的底上，外形和边由各平台自己加
  let inner: CGRect
  /// 胶片本身的范围：按它缩放、居中；安卓单色层只在它里面取形状
  let ribbon: CGRect
}

func load(_ name: String) -> CGImage {
  let data = try! Data(contentsOf: URL(fileURLWithPath: "\(src)/\(name)"))
  return NSBitmapImageRep(data: data)!.cgImage!
}

// 框是对着 1024 原图量的（按亮度找胶片，尾巴尖、后半圈暗处再目测补一点）
let main = Art(
  image: load("embyjav.png"),
  inner: CGRect(x: 24, y: 46, width: 970, height: 920),
  ribbon: CGRect(x: 100, y: 212, width: 790, height: 685))
let vr = Art(
  image: load("embyjav-vr.png"),
  inner: CGRect(x: 32, y: 72, width: 962, height: 866),
  ribbon: CGRect(x: 128, y: 212, width: 772, height: 605))

/// 外形：整块方形 / 圆角方形（Windows、安卓旧版、界面字标）/ 苹果模板（1024 里 824 的圆角方形，四周留边）。
enum Shape { case square, rounded, mac }

func newBitmap(_ size: Int) -> NSBitmapImageRep {
  NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
    samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
    bytesPerRow: size * 4, bitsPerPixel: 32)!
}

func save(_ rep: NSBitmapImageRep, _ path: String) {
  try! FileManager.default.createDirectory(
    atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
  try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}

/// 在位图上画东西。CGContext 的原点在左下，[draw] 里的坐标也是。
func paint(_ rep: NSBitmapImageRep, _ draw: (CGContext) -> Void) {
  NSGraphicsContext.saveGraphicsState()
  let ns = NSGraphicsContext(bitmapImageRep: rep)!
  NSGraphicsContext.current = ns
  ns.imageInterpolation = .high
  draw(ns.cgContext)
  NSGraphicsContext.restoreGraphicsState()
}

/// 把原图的 [crop]（左上原点）画进 [rect]（左下原点）。
func drawCrop(_ cg: CGContext, _ art: Art, _ crop: CGRect, in rect: CGRect) {
  cg.interpolationQuality = .high
  cg.draw(art.image.cropping(to: crop)!, in: rect)
}

/// 应用图标：底板 + 平台外形 + 金色细边（照原图方块的边：左上亮、右下暗）。
func icon(_ art: Art, size: Int, shape: Shape, to path: String) {
  let rep = newBitmap(size)
  let s = CGFloat(size)
  let small = size <= 32
  paint(rep) { cg in
    var rect = CGRect(x: 0, y: 0, width: s, height: s)
    var radius: CGFloat = 0
    switch shape {
    case .square: break
    case .rounded: radius = s * 0.22
    case .mac:
      // Apple 的 macOS 图标模板：1024 画布里 824×824、圆角约 185 的圆角方形，四周各留 100
      rect = rect.insetBy(dx: s * 100 / 1024, dy: s * 100 / 1024)
      radius = s * 185 / 1024
    }
    let box = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
    cg.saveGState()
    cg.addPath(box)
    cg.clip()
    // 原图里胶片约占方块宽度的 77%；小图放大到 92%，16、32 像素上才认得出
    let base = plate(art, size: Int(rect.width.rounded()), fill: small ? 0.92 : 0.80, opaque: true)
    cg.draw(base.cgImage!, in: rect)
    cg.restoreGState()
    // 16–32 像素上细边只会糊成一圈灰，不画
    if shape != .square && !small {
      let line = max(1, rect.width * 0.012)
      cg.saveGState()
      cg.addPath(CGPath(
        roundedRect: rect.insetBy(dx: line / 2, dy: line / 2),
        cornerWidth: radius - line / 2, cornerHeight: radius - line / 2, transform: nil))
      cg.setLineWidth(line)
      cg.replacePathWithStrokedPath()
      cg.clip()
      let gold = CGGradient(
        colorsSpace: CGColorSpaceCreateDeviceRGB(),
        colors: [
          CGColor(red: 0.86, green: 0.70, blue: 0.47, alpha: 0.75),
          CGColor(red: 0.55, green: 0.42, blue: 0.27, alpha: 0.30),
          CGColor(red: 0.80, green: 0.58, blue: 0.33, alpha: 0.55),
        ] as CFArray,
        locations: [0, 0.55, 1])!
      cg.drawLinearGradient(
        gold, start: CGPoint(x: rect.minX, y: rect.maxY), end: CGPoint(x: rect.maxX, y: rect.minY),
        options: [])
      cg.restoreGState()
    }
  }
  save(rep, path)
}

/// 把胶片缩到画布宽度的 [fill]、放到正中间，返回原图里的 [crop] 应该画到的位置（左下原点）。
func placeRect(_ art: Art, _ crop: CGRect, canvas: CGFloat, fill: CGFloat) -> CGRect {
  let k = fill * canvas / art.ribbon.width
  let cx = art.ribbon.midX, cy = art.ribbon.midY
  let x = canvas / 2 + (crop.minX - cx) * k
  let yTop = canvas / 2 + (crop.minY - cy) * k
  return CGRect(x: x, y: canvas - yTop - crop.height * k, width: crop.width * k, height: crop.height * k)
}

/// 按像素改位图：[crop] 画在了 [drawn]，[f] 拿到像素在原图里的坐标（左上原点）和当前 RGBA（预乘），就地改。
func eachPixel(_ rep: NSBitmapImageRep, _ drawn: CGRect, _ crop: CGRect,
               _ f: (CGPoint, inout [CGFloat]) -> Void) {
  let n = rep.pixelsWide
  let p = rep.bitmapData!
  let k = crop.width / drawn.width
  var c: [CGFloat] = [0, 0, 0, 0]
  for y in 0..<n {
    for x in 0..<n {
      let i = (y * n + x) * 4
      for j in 0..<4 { c[j] = CGFloat(p[i + j]) / 255 }
      // 位图第 y 行是从上往下数的；drawn 是左下原点
      let sx = crop.minX + (CGFloat(x) + 0.5 - drawn.minX) * k
      let sy = crop.minY + (CGFloat(y) + 0.5 - (CGFloat(n) - drawn.maxY)) * k
      f(CGPoint(x: sx, y: sy), &c)
      for j in 0..<4 { p[i + j] = UInt8(max(0, min(255, (c[j] * 255).rounded()))) }
    }
  }
}

func smoothstep(_ a: CGFloat, _ b: CGFloat, _ x: CGFloat) -> CGFloat {
  let t = max(0, min(1, (x - a) / (b - a)))
  return t * t * (3 - 2 * t)
}

/// 离 [rect] 边缘越近越透明：前景层的深色方块边要融进背景层，不能露出一条硬边。
func feather(_ p: CGPoint, _ rect: CGRect, width: CGFloat) -> CGFloat {
  let d = min(p.x - rect.minX, rect.maxX - p.x, p.y - rect.minY, rect.maxY - p.y)
  return smoothstep(0, width, d)
}

/// 墨黑底，和原图方块内部一样带一点斜向明暗。
func background(_ size: Int) -> NSBitmapImageRep {
  let rep = newBitmap(size)
  let s = CGFloat(size)
  paint(rep) { cg in
    let g = CGGradient(
      colorsSpace: CGColorSpaceCreateDeviceRGB(),
      colors: [
        CGColor(red: 0.09, green: 0.09, blue: 0.083, alpha: 1),
        CGColor(red: 0.031, green: 0.035, blue: 0.031, alpha: 1),
        CGColor(red: 0.075, green: 0.063, blue: 0.047, alpha: 1),
      ] as CFArray,
      locations: [0, 0.5, 1])!
    cg.drawLinearGradient(g, start: CGPoint(x: 0, y: s), end: CGPoint(x: s, y: 0), options: [])
  }
  return rep
}

/// 底板：原图方块内部缩小放正中、四周羽化成透明；[opaque] 时再垫上墨黑底（应用图标），
/// 不垫就是安卓前景层（背景层单独给）。
func plate(_ art: Art, size: Int, fill: CGFloat, opaque: Bool) -> NSBitmapImageRep {
  let fg = newBitmap(size)
  let rect = placeRect(art, art.inner, canvas: CGFloat(size), fill: fill)
  paint(fg) { drawCrop($0, art, art.inner, in: rect) }
  eachPixel(fg, rect, art.inner) { p, c in
    let a = feather(p, art.inner, width: 60)
    for j in 0..<4 { c[j] *= a }
  }
  guard opaque else { return fg }
  let rep = background(size)
  paint(rep) { $0.draw(fg.cgImage!, in: CGRect(x: 0, y: 0, width: size, height: size)) }
  return rep
}

/// 一套安卓图标：旧版 ic_launcher（圆角方形）+ 自适应图标三层 + anydpi-v26 的 xml。
func android(_ art: Art, res: String) {
  let densities = [("mdpi", 1.0), ("hdpi", 1.5), ("xhdpi", 2.0), ("xxhdpi", 3.0), ("xxxhdpi", 4.0)]
  for (name, scale) in densities {
    let dir = "\(res)/mipmap-\(name)"
    icon(art, size: Int(48 * scale), shape: .rounded, to: "\(dir)/ic_launcher.png")
    let size = Int(108 * scale)
    // 108dp 画布里只有中间 66dp 的圆一定看得见，胶片宽度占 60%
    let fill: CGFloat = 0.60
    save(plate(art, size: size, fill: fill, opaque: false), "\(dir)/ic_launcher_foreground.png")
    save(background(size), "\(dir)/ic_launcher_background.png")

    // 单色（安卓 13 的主题图标）：系统只看形状。按亮度抠出胶片（齿孔是暗的，自然镂空），画成白色
    let mono = newBitmap(size)
    let monoRect = placeRect(art, art.ribbon, canvas: CGFloat(size), fill: fill)
    paint(mono) { drawCrop($0, art, art.ribbon, in: monoRect) }
    eachPixel(mono, monoRect, art.ribbon) { p, c in
      let lum = 0.3 * c[0] + 0.59 * c[1] + 0.11 * c[2]
      let a = smoothstep(0.10, 0.28, lum) * feather(p, art.ribbon, width: 12) * c[3]
      c = [a, a, a, a]
    }
    save(mono, "\(dir)/ic_launcher_monochrome.png")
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

// ---- macOS（client/macos/.../AppIcon.appiconset，文件名照 Contents.json）
let mac = "\(root)/client/macos/Runner/Assets.xcassets/AppIcon.appiconset"
for size in [16, 32, 64, 128, 256, 512, 1024] {
  icon(main, size: size, shape: .mac, to: "\(mac)/app_icon_\(size).png")
}

// ---- Windows（客户端程序和安装程序共用这个 .ico）
let tmp = NSTemporaryDirectory() + "embyjav_icons"
var layers: [(Int, String)] = []
for size in [16, 24, 32, 48, 64, 128, 256] {
  let png = "\(tmp)/win_\(size).png"
  icon(main, size: size, shape: .rounded, to: png)
  layers.append((size, png))
}
writeIco(layers, to: "\(root)/client/windows/runner/resources/app_icon.ico")

// ---- 安卓：EmbyJav（手机和 Quest 平面窗口），EmbyJav VR（quest_player）
android(main, res: "\(root)/client/android/app/src/main/res")
android(vr, res: "\(root)/quest_player/app/src/main/res")

// ---- 界面字标（client/lib/ui/widgets.dart 的 BrandMark，最大显示 44，三倍屏要 132）
icon(main, size: 192, shape: .rounded, to: "\(root)/client/assets/brand_mark.png")

// ---- 预览：Mac 大图、安卓圆形裁切后的样子（不进安装包）
let preview = "\(root)/packaging/icons/preview"
icon(main, size: 512, shape: .mac, to: "\(preview)/embyjav-mac.png")
icon(vr, size: 512, shape: .mac, to: "\(preview)/embyjav-vr-mac.png")
for (name, res) in [("embyjav", "client/android"), ("embyjav-vr", "quest_player")] {
  let dir = "\(root)/\(res)/app/src/main/res/mipmap-xxxhdpi"
  let rep = newBitmap(432)
  paint(rep) { cg in
    // 安卓圆形图标：108dp 里中间 72dp 可见；这里按可见区画圆裁切
    let visible = CGRect(x: 72, y: 72, width: 288, height: 288)
    cg.addEllipse(in: visible)
    cg.clip()
    for layer in ["background", "foreground"] {
      let img = NSBitmapImageRep(data: try! Data(contentsOf: URL(fileURLWithPath: "\(dir)/ic_launcher_\(layer).png")))!
      cg.draw(img.cgImage!, in: CGRect(x: 0, y: 0, width: 432, height: 432))
    }
  }
  save(rep, "\(preview)/\(name)-android.png")
  let mono = NSBitmapImageRep(data: try! Data(contentsOf: URL(fileURLWithPath: "\(dir)/ic_launcher_monochrome.png")))!
  let m = newBitmap(432)
  paint(m) { cg in
    cg.setFillColor(CGColor(red: 0.2, green: 0.25, blue: 0.3, alpha: 1))
    cg.fill(CGRect(x: 0, y: 0, width: 432, height: 432))
    cg.draw(mono.cgImage!, in: CGRect(x: 0, y: 0, width: 432, height: 432))
  }
  save(m, "\(preview)/\(name)-android-mono.png")
}
print("图标已生成")
