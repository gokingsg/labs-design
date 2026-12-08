import Foundation
import Security

public struct KeychainError: Error, Equatable, CustomStringConvertible {
    public let status: OSStatus
    public let operation: String
    public var description: String { "Keychain \(operation)失败（OSStatus \(status)）" }
}

/// Keychain 凭证存储，实现契约 `CredentialStore`（docs/19 §3.4、D3：账号会话与各工作流令牌只存 Keychain）。
///
/// 键名规则（`kSecAttrAccount`，service 固定为 `io.insea.labs-design.alpha`）：
/// - 工作流令牌：`project/<项目 id>/role/<角色>/token`
/// - 工作流 id ：`project/<项目 id>/role/<角色>/workflow`
/// - 账号会话  ：`account/session`
///
/// 项目 id 为 Alpha 项目（4076 / 4336，docs/19 §3.7.7）；角色名见 docs/19 §1 的执行方映射
/// （generate、refine、canvas、creative、style、illustration、rationale、fusion、separation、
/// vectorize、slideStyle、slideStyleAuto、deck、presentation）。
public final class KeychainCredentialStore: CredentialStore, @unchecked Sendable {
    public static let defaultService = "io.insea.labs-design.alpha"

    public let service: String

    public init(service: String = KeychainCredentialStore.defaultService) {
        self.service = service
    }

    // MARK: - 键名

    public static func tokenAccount(project: String, role: String) -> String { "project/\(project)/role/\(role)/token" }
    public static func workflowAccount(project: String, role: String) -> String { "project/\(project)/role/\(role)/workflow" }
    public static let sessionAccount = "account/session"

    // MARK: - CredentialStore

    public func credential(role: String, project: String) -> (workflowId: String, credential: AlphaCredential)? {
        guard let workflowId = read(account: Self.workflowAccount(project: project, role: role)),
              let token = read(account: Self.tokenAccount(project: project, role: role)),
              !workflowId.isEmpty, !token.isEmpty else { return nil }
        return (workflowId, .token(token))
    }

    // MARK: - 工作流凭证

    /// 写入一个项目 × 角色的工作流 id 与令牌。
    public func store(workflowId: String, token: String, role: String, project: String) throws {
        try write(workflowId, account: Self.workflowAccount(project: project, role: role))
        try write(token, account: Self.tokenAccount(project: project, role: role))
    }

    /// 删除一个项目 × 角色的两个条目。
    public func deleteCredentials(role: String, project: String) {
        remove(account: Self.workflowAccount(project: project, role: role))
        remove(account: Self.tokenAccount(project: project, role: role))
    }

    /// 已配置（工作流 id 与令牌齐全）的角色名列表。只返回角色名，不返回任何值。
    public func configuredRoles(project: String) -> [String] {
        let accounts = listAccounts()
        let tokenPrefix = "project/\(project)/role/"
        let roles = accounts.compactMap { account -> String? in
            guard account.hasPrefix(tokenPrefix), account.hasSuffix("/token") else { return nil }
            let middle = account.dropFirst(tokenPrefix.count).dropLast("/token".count)
            return middle.isEmpty ? nil : String(middle)
        }
        return roles
            .filter { accounts.contains(Self.workflowAccount(project: project, role: $0)) }
            .sorted()
    }

    // MARK: - 账号会话（只存 Keychain，D3）

    public func storeSession(_ session: String) throws { try write(session, account: Self.sessionAccount) }
    public func session() -> String? { read(account: Self.sessionAccount) }
    public func deleteSession() { remove(account: Self.sessionAccount) }

    /// 删除本 service 名下全部条目。供设置页「清除全部」与测试清理（测试用独立 service 名）。
    /// 注意：macOS 传统钥匙串上，只按 class+service 的 SecItemDelete 每次只删第一条匹配项，
    /// 必须循环删到不再返回 errSecSuccess（集成审查实测会残留多条）。
    public func removeAll() {
        let query = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service] as CFDictionary
        while SecItemDelete(query) == errSecSuccess {}
    }

    // MARK: - SecItem 基础操作

    private func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    private func write(_ value: String, account: String) throws {
        let data = Data(value.utf8)
        var attributes = query(account)
        attributes[kSecValueData as String] = data
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        let status = SecItemAdd(attributes as CFDictionary, nil)
        switch status {
        case errSecSuccess: return
        case errSecDuplicateItem:
            let update = SecItemUpdate(query(account) as CFDictionary, [kSecValueData as String: data] as CFDictionary)
            guard update == errSecSuccess else { throw KeychainError(status: update, operation: "更新") }
        default:
            throw KeychainError(status: status, operation: "写入")
        }
    }

    private func read(account: String) -> String? {
        var item = query(account)
        item[kSecReturnData as String] = true
        item[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(item as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private func remove(account: String) { SecItemDelete(query(account) as CFDictionary) }

    private func listAccounts() -> Set<String> {
        let item = [kSecClass as String: kSecClassGenericPassword,
                    kSecAttrService as String: service,
                    kSecReturnAttributes as String: true,
                    kSecMatchLimit as String: kSecMatchLimitAll] as [String: Any]
        var result: AnyObject?
        guard SecItemCopyMatching(item as CFDictionary, &result) == errSecSuccess,
              let entries = result as? [[String: Any]] else { return [] }
        return Set(entries.compactMap { $0[kSecAttrAccount as String] as? String })
    }
}
