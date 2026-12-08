import SwiftUI
import XCTest
@testable import LabsDesign

/// 回归（2026-12-08 冒烟发现）：账号视图把 AlphaAccountCenter 当普通属性持有，
/// 登录成功后界面不刷新，切换设置分页才显示「已登录」。所有持有它的视图必须观察它。
@MainActor
final class AlphaAccountObservationTests: XCTestCase {
    private func assertObserves(_ view: Any, file: StaticString = #filePath, line: UInt = #line) {
        let child = Mirror(reflecting: view).children.first { $0.label == "_center" }
        XCTAssertNotNil(child, "\(type(of: view)) 应有 center 属性", file: file, line: line)
        XCTAssertTrue(child.map { $0.value is ObservedObject<AlphaAccountCenter> } ?? false,
                      "\(type(of: view)) 必须用 @ObservedObject 持有 AlphaAccountCenter", file: file, line: line)
    }

    func testAccountViewsObserveCenter() {
        let center = AlphaAccountCenter.shared
        assertObserves(AlphaSettingsView())
        assertObserves(AlphaAccountSection())
        assertObserves(AlphaRoleAccessHint(role: "generate"))
        assertObserves(AlphaLoginStateView(center: center))
        assertObserves(AlphaImportSection(center: center))
        assertObserves(AlphaAvailabilityView(center: center))
    }
}
