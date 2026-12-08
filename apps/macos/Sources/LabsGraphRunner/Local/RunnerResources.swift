import Foundation
import LabsGraphCore

/// SwiftPM 的 Bundle.module 在应用包内可能直接崩溃；必须先检查签名允许的 Resources 位置。
public enum RunnerResources {
  public static var bundle: Bundle {
    if let url = Bundle.main.resourceURL?.appendingPathComponent(
      "LabsDesign_LabsGraphRunner.bundle"),
      let bundle = Bundle(url: url)
    {
      return bundle
    }
    return Bundle.module
  }
  public static func url(_ relativePath: String) throws -> URL {
    guard !relativePath.hasPrefix("/"), !relativePath.split(separator: "/").contains(".."),
      let root = bundle.resourceURL
    else {
      throw ResourceError.invalidPath
    }
    let url = root.appendingPathComponent("Resources", isDirectory: true).appendingPathComponent(
      relativePath)
    guard FileManager.default.fileExists(atPath: url.path) else {
      throw ResourceError.missing(relativePath)
    }
    return url
  }
  public enum ResourceError: Error {
    case invalidPath, missing(String)
  }
}

/// 对每个条目保留原始对象，包含未来新增的字段。
public struct CatalogEntry: Codable, Equatable {
  public var fields: [String: JSONValue]
  public init(from decoder: Decoder) throws {
    fields = try [String: JSONValue](from: decoder)
  }
  public func encode(to encoder: Encoder) throws {
    try fields.encode(to: encoder)
  }
  public subscript(_ key: String) -> String {
    fields[key]?.stringValue ?? ""
  }
}
public struct IllustrationManifest: JSONObjectCodable, Equatable {
  public var version: String
  public var characters: [CatalogEntry]
  public var assets: [CatalogEntry]
  public var notes: JSONValue
  public var revision: String
  public var extra: [String: JSONValue]
  public init(object: [String: JSONValue]) throws {
    let data = try JSONEncoder().encode(JSONValue.object(object))
    let decoded = try JSONDecoder().decode(Fields.self, from: data)
    version = decoded.version
    characters = decoded.characters
    assets = decoded.assets
    notes = decoded.notes
    revision = decoded.revision
    extra = object.filter {
      !["version", "characters", "assets", "notes", "revision"].contains($0.key)
    }
  }
  private struct Fields: Decodable {
    let version: String
    let characters: [CatalogEntry]
    let assets: [CatalogEntry]
    let notes: JSONValue
    let revision: String
  }
  public var object: [String: JSONValue] {
    var o = extra
    o["version"] = .string(version)
    o["characters"] = .array(characters.map { .object($0.fields) })
    o["assets"] = .array(assets.map { .object($0.fields) })
    o["notes"] = notes
    o["revision"] = .string(revision)
    return o
  }
  public func filter(
    characterId: String? = nil, kind: String? = nil, action: String? = nil, view: String? = nil
  ) -> [CatalogEntry] {
    assets.filter {
      (characterId == nil || $0["characterId"] == characterId!)
        && (kind == nil || $0["kind"] == kind!) && (action == nil || $0["action"] == action!)
        && (view == nil || $0["view"] == view!)
    }
  }
}
public struct StyleManifest: JSONObjectCodable, Equatable {
  public var id: String
  public var name: String
  public var style: JSONValue
  public var assets: [CatalogEntry]
  public var revision: String
  public var extra: [String: JSONValue]
  public init(object: [String: JSONValue]) throws {
    let d = try JSONDecoder().decode(
      Fields.self, from: JSONEncoder().encode(JSONValue.object(object)))
    id = d.id
    name = d.name
    style = d.style
    assets = d.assets
    revision = d.revision
    extra = object.filter { !["id", "name", "style", "assets", "revision"].contains($0.key) }
  }
  private struct Fields: Decodable {
    let id: String
    let name: String
    let style: JSONValue
    let assets: [CatalogEntry]
    let revision: String
  }
  public var object: [String: JSONValue] {
    var o = extra
    o["id"] = .string(id)
    o["name"] = .string(name)
    o["style"] = style
    o["assets"] = .array(assets.map { .object($0.fields) })
    o["revision"] = .string(revision)
    return o
  }
  /// StyleBody 的分类精确匹配和 name/classification/view 不区分大小写子串匹配。
  public func filter(category: String = "", search: String = "") -> [CatalogEntry] {
    assets.filter {
      (category.isEmpty || $0["category"] == category)
        && "\($0["name"]) \($0["classification"]) \($0["view"])".lowercased().contains(
          search.lowercased())
    }
  }
}
public enum RunnerCatalogs {
  public static func illustrations() throws -> IllustrationManifest {
    try JSONDecoder().decode(
      IllustrationManifest.self,
      from: Data(contentsOf: RunnerResources.url("illustrations/manifest.json")))
  }
  public static func styles() throws -> StyleManifest {
    try JSONDecoder().decode(
      StyleManifest.self, from: Data(contentsOf: RunnerResources.url("styles/manifest.json")))
  }
}
