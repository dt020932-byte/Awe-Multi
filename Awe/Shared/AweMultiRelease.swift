// SPDX-License-Identifier: GPL-3.0-only
import Foundation

/// 发行页、内置更新、反馈共用同一个仓库地址。
enum AweMultiRelease {
    static let site = URL(string: "https://github.com/dt020932-byte/Awe-Multi")!
    static let latest = site.appending(path: "releases/latest")
    static let issues = site.appending(path: "issues")

    static func tag(from location: String) -> String? {
        guard let url = URL(string: location, relativeTo: latest)?.absoluteURL,
              url.scheme == site.scheme, url.host == site.host, url.port == nil,
              url.path == site.path + "/releases/tag/" + url.lastPathComponent,
              version(from: url.lastPathComponent) != nil else { return nil }
        return url.lastPathComponent
    }

    static func version(from tag: String) -> String? {
        guard tag.hasPrefix("v") else { return nil }
        let parts = tag.dropFirst().split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3, parts.allSatisfy({ !$0.isEmpty && $0.utf8.allSatisfy { (48...57).contains($0) } }) else { return nil }
        return parts.joined(separator: ".")
    }

    static func page(_ tag: String) -> URL { site.appending(path: "releases/tag/\(tag)") }
    static func asset(_ tag: String, _ name: String) -> URL { site.appending(path: "releases/download/\(tag)/\(name)") }
    static func packageName(_ version: String) -> String { "Awe-Multi-\(version)-unsigned.ipa" }

    static func checksum(in manifest: String, for name: String) -> String? {
        for line in manifest.split(whereSeparator: \.isNewline) {
            let fields = line.split(whereSeparator: \.isWhitespace)
            guard fields.count == 2, fields[1] == name || fields[1] == "*" + name else { continue }
            let digest = fields[0].lowercased()
            if digest.utf8.count == 64, digest.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) {
                return digest
            }
        }
        return nil
    }
}
