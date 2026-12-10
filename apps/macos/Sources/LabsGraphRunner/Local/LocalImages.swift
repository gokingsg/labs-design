import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum LocalImageError: Error, LocalizedError {
  case decode, encode, invalidSize
  public var errorDescription: String? {
    switch self {
    case .decode:
      return "无法解码图像。"
    case .encode:
      return "无法编码图像。"
    case .invalidSize:
      return "图像尺寸无效。"
    }
  }
}
public struct RGBAPixels {
  public let width: Int
  public let height: Int
  public let rgba: [UInt8]
}
public enum LocalImages {
  /// Core Graphics 先绘制到预乘 sRGB，再还原为非预乘 RGBA8。
  public static func decode(_ data: Data, maxDimension: Int? = nil) throws -> RGBAPixels {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
      let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
    else {
      throw LocalImageError.decode
    }
    guard maxDimension == nil || maxDimension! > 0 else {
      throw LocalImageError.invalidSize
    }
    let scale =
      maxDimension.map { min(1.0, Double($0) / Double(max(image.width, image.height))) } ?? 1
    return try pixels(
      image, width: max(1, Int((Double(image.width) * scale).rounded())),
      height: max(1, Int((Double(image.height) * scale).rounded())))
  }
  private static func pixels(_ image: CGImage, width w: Int, height h: Int) throws -> RGBAPixels {
    guard w > 0, h > 0, w <= Int.max / 4 / h else {
      throw LocalImageError.invalidSize
    }
    var bytes = [UInt8](repeating: 0, count: w * h * 4)
    guard let color = CGColorSpace(name: CGColorSpace.sRGB) else {
      throw LocalImageError.decode
    }
    let ok = bytes.withUnsafeMutableBytes { ptr -> Bool in
      guard
        let ctx = CGContext(
          data: ptr.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
          space: color,
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            | CGBitmapInfo.byteOrder32Big.rawValue)
      else {
        return false
      }
      ctx.translateBy(x: 0, y: CGFloat(h))
      ctx.scaleBy(x: 1, y: -1)
      ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
      return true
    }
    guard ok else {
      throw LocalImageError.decode
    }
    for i in stride(from: 0, to: bytes.count, by: 4) {
      let alpha = Int(bytes[i + 3])
      if alpha > 0 && alpha < 255 {
        for j in 0..<3 {
          bytes[i + j] = UInt8(min(255, (Int(bytes[i + j]) * 255 + alpha / 2) / alpha))
        }
      }
    }
    return RGBAPixels(width: w, height: h, rgba: bytes)
  }
  /// 等价 sips 1600/82 的参数；失败时原样返回。
  public static func jpegOrOriginal(_ data: Data) -> Data {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
      let image = CGImageSourceCreateThumbnailAtIndex(
        source, 0,
        [
          kCGImageSourceCreateThumbnailFromImageAlways: true,
          kCGImageSourceCreateThumbnailWithTransform: true,
          kCGImageSourceThumbnailMaxPixelSize: 1600,
        ] as CFDictionary)
    else {
      return data
    }
    let output = NSMutableData()
    guard
      let dest = CGImageDestinationCreateWithData(
        output, UTType.jpeg.identifier as CFString, 1, nil)
    else {
      return data
    }
    CGImageDestinationAddImage(
      dest, image, [kCGImageDestinationLossyCompressionQuality: 0.82] as CFDictionary)
    guard CGImageDestinationFinalize(dest) else {
      return data
    }
    return output as Data
  }
  /// 使用系统 SVG 解码器。仅接受显式提供的字节，不主动加载网络资源。
  public static func svgToPNG(_ data: Data) throws -> Data {
    guard let image = NSImage(data: data), image.size.width > 0, image.size.height > 0 else {
      throw LocalImageError.decode
    }
    let w = Int(image.size.width.rounded())
    let h = Int(image.size.height.rounded())
    guard w > 0, h > 0, w <= 8192, h <= 8192 else {
      throw LocalImageError.invalidSize
    }
    guard let color = CGColorSpace(name: CGColorSpace.sRGB),
      let ctx = CGContext(
        data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: color,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
          | CGBitmapInfo.byteOrder32Big.rawValue)
    else {
      throw LocalImageError.decode
    }
    NSGraphicsContext.saveGraphicsState()
    defer {
      NSGraphicsContext.restoreGraphicsState()
    }
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
    image.draw(
      in: NSRect(x: 0, y: 0, width: w, height: h), from: .zero, operation: .copy, fraction: 1)
    guard let cg = ctx.makeImage() else {
      throw LocalImageError.decode
    }
    let output = NSMutableData()
    guard
      let dest = CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil)
    else {
      throw LocalImageError.encode
    }
    CGImageDestinationAddImage(dest, cg, nil)
    guard CGImageDestinationFinalize(dest) else {
      throw LocalImageError.encode
    }
    return output as Data
  }
}

extension LocalImages {
  /// 色板的图片输出：五色纵向等分堆叠的纯色 PNG（参考 Weavy 的 Color palette）。
  public static func palettePNG(_ hexes: [String], width: Int = 1000, band: Int = 200) -> Data? {
    let colors = hexes.compactMap(rgb)
    guard !colors.isEmpty, let space = CGColorSpace(name: CGColorSpace.sRGB),
      let ctx = CGContext(
        data: nil, width: width, height: band * colors.count, bitsPerComponent: 8, bytesPerRow: 0,
        space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }
    // CG 原点在左下：第一种颜色画在最上面。
    for (index, color) in colors.enumerated() {
      ctx.setFillColor(CGColor(srgbRed: color.0, green: color.1, blue: color.2, alpha: 1))
      ctx.fill(CGRect(x: 0, y: band * (colors.count - 1 - index), width: width, height: band))
    }
    guard let image = ctx.makeImage() else { return nil }
    let output = NSMutableData()
    guard let dest = CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil) else { return nil }
    CGImageDestinationAddImage(dest, image, nil)
    return CGImageDestinationFinalize(dest) ? output as Data : nil
  }

  private static func rgb(_ hex: String) -> (CGFloat, CGFloat, CGFloat)? {
    let digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
    guard digits.count == 6, let value = UInt32(digits, radix: 16) else { return nil }
    return (CGFloat((value >> 16) & 0xff) / 255, CGFloat((value >> 8) & 0xff) / 255, CGFloat(value & 0xff) / 255)
  }
}
