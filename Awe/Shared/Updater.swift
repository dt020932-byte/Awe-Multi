// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI

/// GitHub 上有没有新版本。
/// 不用它的 API：没登录一小时只给 60 次，按出口 IP 算，同一个运营商出口、同一个代理的人共用，用完就什么都拿不到。
/// 版本、日期、日志、安装包都从普通网页拿，没有次数限制
@MainActor
@Observable
final class Updater {
    static let shared = Updater()

    struct Release: Hashable {
        let version: String
        var notes = ""
        var date: Date?
        let page: URL
        var package: URL?
        var sha256: String?
    }

    static let current = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
    /// 比现在新的版本号
    private(set) var latest: String?
    private var seen = UserDefaults.standard.string(forKey: "update.seen") { didSet { UserDefaults.standard.set(seen, forKey: "update.seen") } }
    /// 有新版本，还没点进去看过
    var hasNews: Bool { latest != nil && latest != seen }
    func markSeen() { seen = latest }

    @ObservationIgnored private let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 15
        return URLSession(configuration: c, delegate: StaysPut(), delegateQueue: nil)
    }()

    /// 打开时悄悄看一眼
    func peek() async { if let tag = try? await newest() { latest = Self.newer(tag) } }

    /// 最新一版的标签：看 releases/latest 跳到哪。还没发过版是 nil
    private func newest() async throws -> String? {
        let (_, response) = try await session.data(from: AweMultiRelease.latest)
        guard let r = response as? HTTPURLResponse, (300..<400).contains(r.statusCode),
              let location = r.value(forHTTPHeaderField: "Location"),
              let tag = AweMultiRelease.tag(from: location) else { throw CheckError() }
        return tag
    }

    /// 没有更新的就是 nil
    func check() async throws -> Release? {
        let tag: String?
        do { tag = try await newest() } catch { throw CheckError() }
        latest = tag.flatMap(Self.newer)
        guard let tag, let latest else { return nil }
        let name = AweMultiRelease.packageName(latest)
        async let feed = read(AweMultiRelease.site.appending(path: "releases.atom"))
        async let checksums = read(AweMultiRelease.asset(tag, "SHA256SUMS.txt"), followsRedirects: true)
        let entry = await feed.components(separatedBy: "<entry>").first { $0.contains("/releases/tag/\(tag)\"") } ?? ""
        let sha256 = AweMultiRelease.checksum(in: await checksums, for: name)
        return Release(version: latest,
                       notes: entry.firstMatch(of: /<content[^>]*>([\s\S]*?)<\/content>/).map { Self.plain(String($0.1)) } ?? "",
                       date: entry.firstMatch(of: /<updated>([^<]+)</).flatMap { try? Date(String($0.1), strategy: .iso8601) },
                       page: AweMultiRelease.page(tag),
                       package: AweMultiRelease.asset(tag, name),
                       sha256: sha256)
    }

    private func read(_ url: URL, followsRedirects: Bool = false) async -> String {
        let request = URLRequest(url: url, timeoutInterval: 15)
        let loader = followsRedirects ? URLSession.shared : session
        guard let (d, r) = try? await loader.data(for: request),
              (r as? HTTPURLResponse)?.statusCode == 200 else { return "" }
        return String(decoding: d, as: UTF8.self)
    }

    /// 日志是转义过的网页，还原成 UpdateScreen 认得的那几样写法
    private static func plain(_ s: String) -> String {
        func decode(_ s: String) -> String {
            [("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&amp;", "&")].reduce(s) { $0.replacingOccurrences(of: $1.0, with: $1.1) }
        }
        let t = decode(s)
            .replacing(/<li>\s*(<p>)?/, with: "\n- ").replacing(/<h[1-6][^>]*>/, with: "\n# ")
            .replacing(/<\/?(strong|b)>/, with: "**")
            .replacing(/<a [^>]*href="([^"]+)"[^>]*>([\s\S]*?)<\/a>/) { "[\($0.2)](\($0.1))" }
            .replacing(/<[^>]+>/, with: "")
        return decode(t)
    }

    private struct CheckError: LocalizedError { var errorDescription: String? { "检测失败，请稍后重试" } }

    private static func newer(_ tag: String) -> String? {
        guard let v = AweMultiRelease.version(from: tag) else { return nil }
        return v.compare(current, options: .numeric) == .orderedDescending ? v : nil
    }

    /// 装了 LCSign 就能把安装包直接交给它
    static func lcsign(_ r: Release) -> URL? {
        guard let package = r.package, UIApplication.shared.canOpenURL(URL(string: "loadcontroller://import")!) else { return nil }
        var c = URLComponents(string: "loadcontroller://import")!
        c.queryItems = [.init(name: "url", value: package.absoluteString), .init(name: "name", value: AweMultiRelease.packageName(r.version))] + (r.sha256.map { [.init(name: "sha256", value: $0)] } ?? [])
        return c.url
    }

    /// 只要知道跳去哪，不用跟过去
    private final class StaysPut: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest) async -> URLRequest? { nil }
    }
}

/// 特别小的一颗红点
struct NewsDot: View {
    static let size: CGFloat = 5
    var body: some View { Circle().fill(Color.brand).frame(width: Self.size, height: Self.size) }
}
