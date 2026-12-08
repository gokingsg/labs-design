import Foundation

/// 应用使用的完整执行器表：PC05a 的九个图像类角色 + PC05b 的三个演示文稿角色。
/// 集成负责人补充（2026-12-08）；`WorkflowRunner(executors: StandardExecutors.all())`。
public enum StandardExecutors {
    public static let presentationRoles = ["slideStyle", "slideStyleAuto", "deck"]

    public static func all() -> [String: NodeExecutor] {
        var table = ImageSupport.imageExecutors()
        table["slideStyle"] = SlideStyleExecutor(mode: .library)
        table["slideStyleAuto"] = SlideStyleExecutor(mode: .auto)
        table["deck"] = DeckExecutor()
        return table
    }
}
