import Foundation
import LabsProjectStore
import SwiftUI

/// 表单采用同一条路径预览与提交；若确定后目标被占用，保留表单并显示存储层错误。
@MainActor
final class ProjectFolderForm: ObservableObject {
    struct Location: Equatable {
        let name: String
        let parent: URL?
    }

    @Published var parent: URL?
    @Published private(set) var error: String?
    @Published private(set) var target: URL?
    private var resolved: Location?

    static func projectName(_ text: String) -> String {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "未命名项目" : value
    }

    func destination(for location: Location) -> URL? { resolved == location ? target : nil }

    func updateLocation(_ location: Location, library: ProjectLibrary) async {
        let result: Result<URL?, Error>
        if let parent = location.parent {
            result = await Task.detached(priority: .utility) {
                Result { parent.appendingPathComponent(try SafeName.unique(location.name, ext: "", in: parent), isDirectory: true) }
            }.value
        } else {
            result = .success(library.suggestedFolder(for: location.name))
        }
        guard !Task.isCancelled else { return }
        resolved = location
        switch result {
        case .success(let url): target = url; error = nil
        case .failure(let issue): target = nil; error = issue.localizedDescription
        }
    }

    func submit(_ location: Location, brief: String, style: String, bindingID: String?, library: ProjectLibrary) -> ProjectManifest? {
        guard let target = destination(for: location) else { return nil }
        do {
            let folder: ProjectFolder
            if let bindingID {
                folder = try library.create(name: location.name, brief: brief, style: style, at: target, id: bindingID)
            } else {
                folder = try library.create(name: location.name, brief: brief, style: style, at: target)
            }
            error = nil
            return folder.manifest
        } catch let issue {
            error = issue.localizedDescription
            return nil
        }
    }
}
