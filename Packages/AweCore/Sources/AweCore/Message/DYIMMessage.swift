// SPDX-License-Identifier: GPL-3.0-only
import Foundation

struct DYIMMessage: Equatable, Identifiable {
    let serverID: UInt64
    let type: Int           // 7 = 普通消息（content 里 aweType 区分文字/视频卡等）
    let sender: UInt64
    let createdMS: UInt64
    let content: String     // JSON 原文
    var secSender: String = ""
    var index: UInt64 = 0           // index_in_conversation（翻页游标）
    var indexV2: UInt64 = 0         // index_in_conversation_v2（已读上报用）
    var status: Int = 0             // 12 status
    var clientID: String = ""       // ext s:client_message_id
    var ext: [String: String] = [:]
    /// 系统提示（SYSTEM=1 / SYSTEM_COMPAT=1006 / 服务端下发）：如「对方回复或关注你之前，只能发送一条文字消息」
    var isSystem: Bool { type == 1 || type == 1006 || ext["a:is_server"] == "true" }
    /// 同官方 Message.visible：服务端禁用(status=1)、特殊消息(≥50000)不显示；s:visible / s:invisible 名单按自己 uid 判断
    func visible(to me: UInt64) -> Bool {
        if status == 1 || type >= 50000 { return false }
        guard me > 0 else { return true }
        let mine = String(me)
        if let v = ext["s:visible"], !v.isEmpty { return v.split(separator: ",").contains { $0 == mine } }
        if let v = ext["s:invisible"], !v.isEmpty { return !v.split(separator: ",").contains { $0 == mine } }
        return true
    }
    var id: String { serverID > 0 ? String(serverID) : clientID }
    /// 列表行标识：本地「发送中」气泡和服务端回来的同一条共用 client_message_id，换成正式消息时不重建、不闪
    var rowKey: String { clientID.isEmpty ? id : "c:" + clientID }
    /// 本地发送状态（只在自己刚发的气泡上）：-1 发送中 / -2 没发出去 / -3 结果未确认
    static let sending = -1, sendFailed = -2, sendUnconfirmed = -3
    var json: [String: Any] {
        guard let d = content.data(using: .utf8),
              let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return [:] }
        return o
    }
    var text: String? { json["text"] as? String }

    /// 消息内容分类（抖音 aweType）：只解析界面要画的几类，其余按「未支持」显示提示
    enum Body: Equatable {
        case text(String)
        case sticker(url: URL?, width: Int, height: Int)
        /// 私信图片：服务端存的是 AES-256-GCM 加密文件，skey 为十六进制密钥（同官方 imageDecryptor）
        case image(url: URL?, width: Int, height: Int, skey: String)
        case video(itemID: String, cover: URL?, title: String, author: String, width: Int, height: Int)
        case recalled
        case system(String)
        case unsupported(Int)
    }
    var body: Body {
        let o = json
        let awe = (o["aweType"] as? NSNumber)?.intValue ?? 0
        func url(_ key: String) -> URL? {
            let d = o[key] as? [String: Any]
            return ((d?["url_list"] as? [String])?.first).flatMap(URL.init(string:))
        }
        func int(_ key: String) -> Int { (o[key] as? NSNumber)?.intValue ?? 0 }
        if isSystem {
            // 末尾的 {{1}} 是 App 里放按钮的位置
            let t = ((o["text"] as? String) ?? (o["tips"] as? String) ?? (o["hint_content"] as? String) ?? "")
                .replacingOccurrences(of: #"\s*\{\{\d+\}\}"#, with: "", options: .regularExpression)
            return .system(t.isEmpty ? "[系统消息]" : t)
        }
        if awe == 700 || awe == 0, let t = o["text"] as? String { return .text(t) }
        switch awe {
        case 500...599:
            return .sticker(url: url("url"), width: int("width"), height: int("height"))
        case 800, 801, 802, 803:
            let id = o["itemId"] as? String ?? (o["itemId"] as? NSNumber)?.stringValue ?? ""
            return .video(itemID: id, cover: url("cover_url") ?? url("content_thumb"),
                          title: o["content_title"] as? String ?? "", author: o["content_name"] as? String ?? "",
                          width: int("cover_width"), height: int("cover_height"))
        case 11054, 11055:
            // 团购 / 地点视频卡（LIFE_MSG_VIDEO_POI）：item_id + cover_url + description
            let cover = o["cover_url"] as? [String: Any]
            let id = o["item_id"] as? String ?? (o["item_id"] as? NSNumber)?.stringValue ?? ""
            return .video(itemID: id, cover: ((cover?["url_list"] as? [String])?.first).flatMap(URL.init(string:)),
                          title: o["description"] as? String ?? "", author: "",
                          width: (cover?["width"] as? NSNumber)?.intValue ?? 0, height: (cover?["height"] as? NSNumber)?.intValue ?? 0)
        case 2702, 2701, 2703, 2704:
            let r = o["resource_url"] as? [String: Any] ?? [:]
            let list = (r["origin_url_list"] as? [String]) ?? (r["large_url_list"] as? [String]) ?? (r["medium_url_list"] as? [String]) ?? (r["url_list"] as? [String]) ?? []
            let w = int("cover_width") > 0 ? int("cover_width") : (r["width"] as? NSNumber)?.intValue ?? 0
            let h = int("cover_height") > 0 ? int("cover_height") : (r["height"] as? NSNumber)?.intValue ?? 0
            return .image(url: list.first.flatMap(URL.init(string:)), width: w, height: h, skey: r["skey"] as? String ?? "")
        case 10500:
            let id = o["itemId"] as? String ?? (o["itemId"] as? NSNumber)?.stringValue ?? ""
            let comment = o["comment"] as? String ?? ""
            return .video(itemID: id, cover: url("cover_url") ?? url("content_thumb"),
                          title: comment.isEmpty ? (o["aweme_title"] as? String ?? "") : "评论：" + comment,
                          author: o["comment_user_name"] as? String ?? "", width: 9, height: 16)
        case 100140:
            let template = ((o["locale_resources"] as? [[String: Any]])?.first?["text"] as? String) ?? ""
            func names(_ key: String) -> String {
                ((o[key] as? [[String: Any]]) ?? []).compactMap { $0["nickname"] as? String }.joined(separator: "、")
            }
            guard !template.isEmpty else { return .system("[群通知]") }
            return .system(template.replacingOccurrences(of: "{0}", with: names("active_users"))
                .replacingOccurrences(of: "{1}", with: names("passive_users")))
        default:
            if type == 15, let hello = o["hello_text"] as? String { return .system("[打招呼] " + hello) }
            if type == 15, let hint = o["hint_text"] as? String, !hint.isEmpty { return .system(hint) }
            if let id = o["itemId"] as? String ?? (o["itemId"] as? NSNumber)?.stringValue, !id.isEmpty,
               o["content_title"] != nil || o["cover_url"] != nil {
                return .video(itemID: id, cover: url("cover_url") ?? url("content_thumb"),
                              title: o["content_title"] as? String ?? "", author: o["content_name"] as? String ?? "",
                              width: int("cover_width"), height: int("cover_height"))
            }
            if o["room_id"] != nil {
                let owner = o["room_owner_name"] as? String ?? ""
                let title = o["push_detail"] as? String ?? ""
                return .system("[直播] " + ([owner, title].filter { !$0.isEmpty }.joined(separator: "：")))
            }
            if let d = (o["description"] as? String) ?? (o["push_detail"] as? String), !d.isEmpty { return .system(d) }
            if let t = o["text"] as? String, !t.isEmpty { return .text(t) }
            if let tip = (o["tips"] as? String) ?? (o["hint_content"] as? String), !tip.isEmpty { return .system(tip) }
            return .unsupported(awe)
        }
    }
    /// 分享卡片里带的作者标识：作品被作者隐藏、详情拿不到时，仍可用它打开作者主页
    var sharedAuthorIDs: (sec: String, uid: String) {
        let o = json
        func str(_ keys: [String]) -> String {
            for k in keys {
                if let v = o[k] as? String, !v.isEmpty { return v }
                if let v = (o[k] as? NSNumber)?.stringValue, !v.isEmpty, v != "0" { return v }
            }
            return ""
        }
        return (str(["sec_uid", "secUid", "sec_user_id", "author_sec_uid"]), str(["uid", "user_id", "author_id", "author_user_id"]))
    }
    /// 会话列表里的一行预览
    var preview: String {
        switch body {
        case .text(let t): t
        case .sticker: "[表情]"
        case .image: "[图片]"
        case .video(_, _, let title, _, _, _): title.isEmpty ? "[视频]" : "[视频] " + title
        case .recalled: "[已撤回]"
        case .system(let t): t
        case .unsupported: "[消息]"
        }
    }
}

extension DYIMMessage {
    /// 网页不提供本地气泡的 ID。只用新出现的同类消息按顺序匹配，每条回执最多使用一次。
    static func reconcile(_ existing: [Self], incoming: [Self], me: UInt64, peer: UInt64?) -> [Self] {
        var rows = Dictionary(existing.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var pending = existing.filter { $0.serverID == 0 && ($0.status == sending || $0.status == sendUnconfirmed) }
        for var message in incoming.sorted(by: earlier) where message.serverID > 0 && message.visible(to: me) {
            if me > 0, message.sender == me, !message.isSystem {
                if message.status != 0 || peer.map({ $0 == 0 || !message.visible(to: $0) }) == true {
                    message.status = sendUnconfirmed
                }
                if rows[message.id] == nil, let i = pending.firstIndex(where: { message.matches($0) }) {
                    rows[pending.remove(at: i).id] = nil
                }
            }
            rows[message.id] = message
        }
        return rows.values.sorted(by: earlier)
    }

    private static func earlier(_ a: Self, _ b: Self) -> Bool {
        (a.createdMS, a.index, a.id) < (b.createdMS, b.index, b.id)
    }

    private func matches(_ local: Self) -> Bool {
        if createdMS < local.createdMS {
            guard local.createdMS - createdMS <= 1_500 else { return false }
        } else if createdMS - local.createdMS > 120_000 { return false }
        switch (body, local.body) {
        case (.text(let text), .text(let expected)): return text == expected
        case (.image, .image): return true
        default: return false
        }
    }
}
