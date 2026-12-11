import Darwin
import Foundation
import WebKit

struct CaptureHTTPImage: Sendable {
    var status: Int
    var location: String? = nil
    var mime: String? = nil
    var data: Data = Data()
}

struct CaptureAssetNetwork: Sendable {
    typealias Resolver = @Sendable (String) async throws -> [String]
    typealias Download = @Sendable (URLRequest) async throws -> CaptureHTTPImage
    var resolve: Resolver
    var download: Download

    static let live = Self(resolve: { await systemAddresses($0) }, download: { try await stream($0) })

    func check(_ url: URL) async throws {
        let checked = try CaptureURLPolicy.normalize(url.absoluteString)
        guard let host = checked.host else { throw CaptureImageError.unavailable }
        let addresses = try await resolve(host)
        guard !addresses.isEmpty, addresses.allSatisfy(Self.isPublicAddress) else {
            throw CaptureError.blocked("图片地址解析到非公开网络。")
        }
        try Task.checkCancellation()
    }

    func load(_ url: URL, pageURL: URL?, cookies: [HTTPCookie]) async throws -> CaptureImageInput {
        var target = url
        for hop in 0...5 {
            try await check(target)
            var request = URLRequest(url: target, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
            request.setValue("image/*", forHTTPHeaderField: "Accept")
            if let pageURL, var referer = URLComponents(url: pageURL, resolvingAgainstBaseURL: false),
               ["http", "https"].contains(referer.scheme?.lowercased() ?? "") {
                referer.fragment = nil
                referer.user = nil
                referer.password = nil
                request.setValue(referer.url?.absoluteString, forHTTPHeaderField: "Referer")
            }
            // 原生兜底不绕过浏览器的第三方 Cookie 策略：只带与页面共享域范围和协议的会话。
            let scoped = cookies.filter { cookie in
                guard let pageURL, pageURL.scheme?.lowercased() == target.scheme?.lowercased(),
                      Self.matchesDomain(cookie, pageURL) else { return false }
                return Self.matches(cookie, target: target)
            }
            for (key, value) in HTTPCookie.requestHeaderFields(with: scoped) {
                request.setValue(value, forHTTPHeaderField: key)
            }
            let reply = try await download(request)
            if [301, 302, 303, 307, 308].contains(reply.status) {
                guard hop < 5, let location = reply.location,
                      let next = URL(string: location, relativeTo: target)?.absoluteURL else {
                    throw CaptureImageError.unavailable
                }
                target = next
                continue
            }
            guard (200..<300).contains(reply.status), !reply.data.isEmpty,
                  reply.data.count <= CaptureArchiveImage.byteLimit else { throw CaptureImageError.unavailable }
            return CaptureImageInput(data: reply.data, mime: reply.mime)
        }
        throw CaptureImageError.unavailable
    }

    static func matches(_ cookie: HTTPCookie, target: URL) -> Bool {
        guard matchesDomain(cookie, target), !cookie.isSecure || target.scheme?.lowercased() == "https",
              cookie.expiresDate.map({ $0 > Date() }) ?? true else { return false }
        let urlPath = URLComponents(url: target, resolvingAgainstBaseURL: false)?.percentEncodedPath ?? ""
        let path = urlPath.isEmpty ? "/" : urlPath
        let scope = cookie.path.isEmpty ? "/" : cookie.path
        return path == scope || path.hasPrefix(scope.hasSuffix("/") ? scope : scope + "/")
    }

    private static func matchesDomain(_ cookie: HTTPCookie, _ url: URL) -> Bool {
        guard let host = url.host?.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".")) else { return false }
        let domain = cookie.domain.lowercased()
        if domain.hasPrefix(".") { return host == String(domain.dropFirst()) || host.hasSuffix(domain) }
        return host == domain
    }

    static func isPublicAddress(_ text: String) -> Bool {
        var v4 = in_addr()
        if inet_pton(AF_INET, text, &v4) == 1 { return !CaptureURLPolicy.isReservedIPv4(text) }
        var v6 = in6_addr()
        guard inet_pton(AF_INET6, text, &v6) == 1 else { return false }
        return withUnsafeBytes(of: &v6) { ip in
            // 仅接受原生全局单播 IPv6；不接受映射、转发、链路本地和文档地址。
            guard ip[0] & 0xe0 == 0x20 else { return false }
            switch (ip[0], ip[1]) {
            case (0x20, 0x01):
                return ip[2] >= 2 && !(ip[2] == 0x0d && ip[3] == 0xb8)
            case (0x20, 0x02): return false
            case (0x3f, 0xff): return ip[2] >= 0x10
            default: return true
            }
        }
    }

    private static func systemAddresses(_ host: String) async -> [String] {
        // 系统解析可能阻塞；不占用主线程或 Swift 并发线程池，等待到期即拒绝。
        let results = AsyncStream<[String]>(bufferingPolicy: .bufferingNewest(1)) { continuation in
            DispatchQueue.global(qos: .utility).async {
                continuation.yield(lookup(host))
                continuation.finish()
            }
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 10) { continuation.finish() }
        }
        for await addresses in results { return addresses }
        return []
    }

    private static func lookup(_ host: String) -> [String] {
        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        hints.ai_socktype = SOCK_STREAM
        var list: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, nil, &hints, &list) == 0, let first = list else { return [] }
        defer { freeaddrinfo(first) }
        var addresses: [String] = []
        var current: UnsafeMutablePointer<addrinfo>? = first
        while let row = current {
            let info = row.pointee
            var name = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(info.ai_addr, info.ai_addrlen, &name, socklen_t(name.count), nil, 0, NI_NUMERICHOST) == 0 else {
                return []
            }
            addresses.append(String(cString: name))
            current = info.ai_next
        }
        return addresses
    }

    private static func stream(_ request: URLRequest) async throws -> CaptureHTTPImage {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 10
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        let session = URLSession(configuration: config, delegate: CaptureAssetNoRedirect(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let (bytes, raw) = try await session.bytes(for: request)
        guard let response = raw as? HTTPURLResponse else { throw CaptureImageError.unavailable }
        let status = response.statusCode
        var output = CaptureHTTPImage(status: status, location: response.value(forHTTPHeaderField: "Location"), mime: response.mimeType)
        if (200..<300).contains(status) {
            let limit = CaptureArchiveImage.byteLimit
            guard response.expectedContentLength <= limit else { throw CaptureImageError.unavailable }
            output.data.reserveCapacity(Int(max(0, response.expectedContentLength)))
            for try await byte in bytes {
                guard output.data.count < limit else { throw CaptureImageError.unavailable }
                output.data.append(byte)
            }
        }
        return output
    }
}

private final class CaptureAssetNoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

@MainActor enum CapturePageImageFetch {
    static func load(_ webView: WKWebView, _ url: URL) async throws -> CaptureImageInput? {
        // 隔离世界不受页面改写 fetch 或冻结计时器影响。浏览器仍负责凭据与跨域读取策略。
        let value = try await CaptureScript.run(webView, Self.script,
                                                arguments: ["url": url.absoluteString, "limit": CaptureArchiveImage.byteLimit],
                                                world: CaptureScript.isolated)
        guard let value else { return nil }
        struct Reply: Decodable { let data: String; let mime: String? }
        let reply = try JSONDecoder().decode(Reply.self, from: Data(value.utf8))
        guard reply.data.utf8.count <= 4 * ((CaptureArchiveImage.byteLimit + 2) / 3),
              let data = Data(base64Encoded: reply.data), !data.isEmpty,
              data.count <= CaptureArchiveImage.byteLimit else { return nil }
        return CaptureImageInput(data: data, mime: reply.mime)
    }

    private static let script = """
        const controller = new AbortController();
        const timer = setTimeout(() => controller.abort(), 10000);
        try {
          const response = await fetch(url, { credentials: 'include', redirect: 'error', signal: controller.signal });
          if (!response.ok || !response.body || Number(response.headers.get('Content-Length')) > limit) return null;
          const reader = response.body.getReader();
          const chunks = [];
          let size = 0;
          for (;;) {
            const {done, value} = await reader.read();
            if (done) break;
            size += value.byteLength;
            if (size > limit) { controller.abort(); return null; }
            chunks.push(value);
          }
          // 用 JSON 保留响应类型；常见格式在 Swift 端根据文件头识别，不依赖服务器声明。
          const data = await new Promise((resolve, reject) => {
            const reader = new FileReader();
            reader.onload = () => resolve(reader.result.split(',')[1]);
            reader.onerror = reject;
            reader.readAsDataURL(new Blob(chunks));
          });
          return JSON.stringify({ data, mime: response.headers.get('Content-Type') });
        } catch (_) { return null; }
        finally { clearTimeout(timer); }
        """
}
