import AppKit
import XCTest
@testable import LabsGraphCanvas

/// 用户反馈（2026-12-09）：必填端口圆点里的「＊」没有对准圆心。按字形实际轮廓居中后，
/// 画出的像素重心应与圆心重合（允许半点误差）。
final class RequiredMarkerCenterTests: XCTestCase {
    private func inkCentroid(_ draw: (CGContext, CGPoint) -> Void) throws -> CGPoint {
        let scale: CGFloat = 8, side: CGFloat = 24
        let pixels = Int(side * scale)
        let context = try XCTUnwrap(CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: pixels * 4,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        // 与画布一致的 y 向下坐标。
        context.translateBy(x: 0, y: CGFloat(pixels)); context.scaleBy(x: scale, y: -scale)
        let center = CGPoint(x: side / 2, y: side / 2)
        draw(context, center)
        let data = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        var sum = CGPoint.zero, total: CGFloat = 0
        for y in 0..<pixels { for x in 0..<pixels {
            let alpha = CGFloat(data[(y * pixels + x) * 4 + 3])
            guard alpha > 0 else { continue }
            sum.x += CGFloat(x) * alpha; sum.y += CGFloat(y) * alpha; total += alpha
        } }
        XCTAssertGreaterThan(total, 0)
        // 位图行 0 在顶部（CGBitmapContext 内存顺序）；换回画布坐标（点）。
        return CGPoint(x: (sum.x / total + 0.5) / scale, y: (sum.y / total + 0.5) / scale)
    }

    func testRequiredAsteriskCentersOnPort() throws {
        let theme = GraphCanvasTheme()
        let marker = CanvasText("＊", size: theme.portRequiredSize, weight: .semibold)
        let centered = try inkCentroid { context, center in marker.drawCentered(in: context, at: center, color: .black) }
        XCTAssertEqual(centered.x, 12, accuracy: 0.5)
        XCTAssertEqual(centered.y, 12, accuracy: 0.5)
        let old = try inkCentroid { context, center in
            marker.draw(in: context, x: center.x - marker.width / 2, centerY: center.y, color: .black)
        }
        print("REQ old centroid \(old) new \(centered)")
    }
}
