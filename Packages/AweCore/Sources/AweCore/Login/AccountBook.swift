// SPDX-License-Identifier: GPL-3.0-only
import Foundation

/// 只保存账号列表所需的资料。登录状态由各自的 WebKit 数据区和 Vault 保管。
public struct SavedAccount: Codable, Identifiable, Equatable {
    public let id: UUID
    public let name: String
    public let avatar: URL?
    let secUID: String?
}

struct AccountBook: Codable, Equatable {
    // 老版本的默认数据区和钥匙串沿用原址，无需重新登录。
    static let legacy = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!
    private(set) var active = legacy
    private(set) var accounts: [SavedAccount] = []

    mutating func register(_ id: UUID) {
        active = id
        guard !accounts.contains(where: { $0.id == id }) else { return }
        accounts.append(SavedAccount(id: id, name: "抖音账号 · " + id.uuidString.prefix(4), avatar: nil, secUID: nil))
    }

    /// 同一用户再次登录时保留新的一份，返回需要清理的旧数据区。
    mutating func identify(_ id: UUID, secUID: String, name: String, avatar: URL?) -> UUID? {
        guard active == id, !secUID.isEmpty, let i = accounts.firstIndex(where: { $0.id == id }) else { return nil }
        accounts[i] = SavedAccount(id: id, name: name.isEmpty ? "抖音用户" : name, avatar: avatar, secUID: secUID)
        let old = accounts.first { $0.id != id && $0.secUID == secUID }?.id
        if let old { remove(old) }
        return old
    }

    mutating func remove(_ id: UUID) { accounts.removeAll { $0.id == id } }
}
