import Foundation
import WebKit

@MainActor
struct CaptureDOMArchive {
    typealias PageFetch = @MainActor (WKWebView, URL) async throws -> CaptureImageInput?
    var network: CaptureAssetNetwork
    var pageFetch: PageFetch

    func archiveImages(in dom: inout [String: Any], webView: WKWebView, files: inout CaptureArchivedFiles) async throws -> Int {
        var inline: [String: String] = [:]
        for asset in dom["assets"] as? [[String: Any]] ?? [] {
            if let id = asset["id"] as? String, let data = asset["data"] as? String { inline[id] = data }
        }
        dom["assets"] = [] as [Any]
        guard let root = dom["root"] as? [String: Any] else { return 0 }
        let references = Self.collect(in: root, inline: inline)
        let pageURL = webView.url
        let needsCookies = references.contains { $0.hasPrefix("http:") || $0.hasPrefix("https:") }
        let cookies = needsCookies ? await webView.configuration.websiteDataStore.httpCookieStore.allCookies() : []
        try Task.checkCancellation()
        var paths: [String: String] = [:]
        try await withThrowingTaskGroup(of: (String, CaptureArchiveImage?).self) { group in
            var pending = references.makeIterator()
            func scheduleNext() {
                guard let ref = pending.next() else { return }
                group.addTask {
                    do {
                        try Task.checkCancellation()
                        let image = try await materialize(ref, webView: webView, pageURL: pageURL, cookies: cookies)
                        return (ref, image)
                    } catch {
                        try Task.checkCancellation()
                        if error is CancellationError { throw error }
                        return (ref, nil)
                    }
                }
            }
            for _ in 0..<4 { scheduleNext() }
            while let (ref, image) = try await group.next() {
                try Task.checkCancellation()
                if let image { paths[ref] = "/web-assets/" + (try files.add(image)) }
                scheduleNext()
            }
        }
        var missed = 0
        dom["root"] = Self.rewrite(root, inline: inline, paths: paths, missed: &missed)
        return missed
    }

    private func materialize(_ ref: String, webView: WKWebView, pageURL: URL?, cookies: [HTTPCookie]) async throws -> CaptureArchiveImage {
        if ref.prefix(5).lowercased() == "data:" { return try await CaptureArchiveImage.normalize(CaptureArchiveImage.dataURL(ref)) }
        guard let url = URL(string: ref) else { throw CaptureImageError.unavailable }
        let blob = url.scheme == "blob"
        if !blob { try await network.check(url) }
        do {
            if let input = try await pageFetch(webView, url) {
                return try await CaptureArchiveImage.normalize(input)
            }
        } catch {
            try Task.checkCancellation()
            if error is CancellationError { throw error }
        }
        guard !blob else { throw CaptureImageError.unavailable }
        try Task.checkCancellation()
        let input = try await network.load(url, pageURL: pageURL, cookies: cookies)
        return try await CaptureArchiveImage.normalize(input)
    }

    private static func imageReference(_ node: [String: Any], inline: [String: String]) -> String? {
        let asset = (node["asset"] as? String).flatMap { inline[$0] }
        return [node["remote"] as? String, node["src"] as? String, asset]
            .compactMap { $0 }.first { !$0.isEmpty }
    }

    private static func collect(in root: [String: Any], inline: [String: String]) -> [String] {
        var refs: [String] = [], seen: Set<String> = [], pending = [root]
        while let node = pending.popLast() {
            if node["type"] as? String == "image", let ref = imageReference(node, inline: inline), seen.insert(ref).inserted {
                refs.append(ref)
            }
            if let ref = (node["styles"] as? [String: Any])?["bgImage"] as? String, !ref.isEmpty, seen.insert(ref).inserted {
                refs.append(ref)
            }
            pending.append(contentsOf: (node["children"] as? [[String: Any]] ?? []).reversed())
        }
        return refs
    }

    private static func rewrite(_ input: [String: Any], inline: [String: String], paths: [String: String],
                                missed: inout Int) -> [String: Any] {
        var node = input
        if node["type"] as? String == "image" {
            let ref = imageReference(node, inline: inline)
            node.removeValue(forKey: "remote")
            node.removeValue(forKey: "src")
            node.removeValue(forKey: "asset")
            if let ref {
                if let path = paths[ref] { node["src"] = path } else { missed += 1 }
            }
        }
        if var styles = node["styles"] as? [String: Any], let ref = styles["bgImage"] as? String, !ref.isEmpty {
            styles["bgImage"] = paths[ref]
            if paths[ref] == nil { missed += 1 }
            node["styles"] = styles
        }
        if let children = node["children"] as? [[String: Any]] {
            node["children"] = children.map { rewrite($0, inline: inline, paths: paths, missed: &missed) }
        }
        return node
    }
}
