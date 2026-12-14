import SwiftUI
import AppKit

@main
struct LabsDesignApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var store = WorkspaceStore()
    @StateObject private var model = AppModel()
    @StateObject private var library = ProjectLibrary()

    var body: some Scene {
        WindowGroup("Labs Design") {
            RootView()
                .environmentObject(store)
                .environmentObject(model)
                .environmentObject(library)
                .task { store.attach(library) }
                .frame(minWidth: 980, minHeight: 640)
                .preferredColorScheme(.light)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1280, height: 840)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("新建项目") { model.showNewProject = true }
                    .keyboardShortcut("n", modifiers: .command)
            }
            CommandGroup(after: .sidebar) {
                Button("界面规范") { model.route = .styleguide }
            }
        }

        Settings {
            SettingsView()
                .environmentObject(store)
                .environmentObject(model)
                .environmentObject(library)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        // 在窗口与页面创建前接好工作日历存储、周会演示与 Google 工作流（docs/21 §4）。
        CalendarServices.bootstrap()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.appearance = NSAppearance(named: .aqua)
        renderSnapshotIfRequested()
        HoverProbe.begin()
        DispatchQueue.main.async {
            for window in NSApp.windows where window.toolbar == nil {
                window.titlebarAppearsTransparent = true
                window.titleVisibility = .hidden
                window.isMovableByWindowBackground = true
                window.backgroundColor = NSColor(Labs.paper)
            }
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) { UIStallMonitor.shared.setActive(true) }
    func applicationDidResignActive(_ notification: Notification) { UIStallMonitor.shared.setActive(false) }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    // 离屏渲染模式:用于视觉回归与无法截屏的环境验证界面。
    // 用法:LabsDesign --snapshot /tmp/out.png [width height]
    private static func snapshotArguments() -> (URL, CGSize, String)? {
        let args = CommandLine.arguments
        guard let index = args.firstIndex(of: "--snapshot"), index + 1 < args.count else { return nil }
        let url = URL(fileURLWithPath: args[index + 1])
        var size = CGSize(width: 1280, height: 840)
        if args.count > index + 3, let w = Double(args[index + 2]), let h = Double(args[index + 3]) {
            size = CGSize(width: w, height: h)
        }
        var route = "projects"
        if let routeIndex = args.firstIndex(of: "--route"), routeIndex + 1 < args.count {
            route = args[routeIndex + 1]
        }
        return (url, size, route)
    }

    private static func snapshotTab() -> String? {
        let args = CommandLine.arguments
        guard let index = args.firstIndex(of: "--tab"), index + 1 < args.count else { return nil }
        return args[index + 1]
    }

    private static func route(named name: String) -> Route? {
        switch name {
        case "projects": return .projects
        case "documents": return .documents
        case "assets": return .assets
        case "styles": return .styles
        case "inspiration": return .inspiration
        case "elements": return .elements
        case "calendar": return .calendar
        case "tasks": return .tasks
        case "account": return .account
        case "styleguide": return .styleguide
        case "canvas": return .canvas
        case "apps": return .apps
        case "website": return .website
        case "capture": return .capture
        default:
            if name.hasPrefix("project:") { return .project(String(name.dropFirst("project:".count))) }
            return nil
        }
    }

    func renderSnapshotIfRequested() {
        guard let (url, size, routeName) = Self.snapshotArguments() else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            let store = WorkspaceStore()
            // 快照渲染的是本机真实界面，只读取项目索引，不会新建或改写项目。
            let library = ProjectLibrary()
            store.attach(library)
            let model = AppModel()
            if let route = Self.route(named: routeName) { model.route = route }
            if let tab = Self.snapshotTab() { model.styleGuideTab = tab }
            let content: AnyView
            if routeName == "settings" {
                content = AnyView(SettingsView().environmentObject(store).environmentObject(model).environmentObject(library))
            } else if routeName == "newproject" {
                content = AnyView(NewProjectSheet().environmentObject(store).environmentObject(model).environmentObject(library))
            } else {
                content = AnyView(RootView().environmentObject(store).environmentObject(model).environmentObject(library))
            }
            let naturalSize: CGSize = routeName == "settings"
                ? CGSize(width: Labs.settingsWidth, height: Labs.settingsHeight)
                : routeName == "newproject" ? CGSize(width: 760, height: 630) : size
            let host = NSHostingView(rootView: content)
            host.frame = NSRect(origin: .zero, size: naturalSize)
            host.layoutSubtreeIfNeeded()
            guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
                NSApp.terminate(nil); return
            }
            host.cacheDisplay(in: host.bounds, to: rep)
            if let data = rep.representation(using: .png, properties: [:]) {
                do { try data.write(to: url, options: .atomic) }
                catch { fputs("快照写入失败：\(error)\n", stderr); exit(1) }
            } else { fputs("快照编码失败\n", stderr); exit(1) }
            NSApp.terminate(nil)
        }
    }
}
