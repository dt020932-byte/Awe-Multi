// SPDX-License-Identifier: GPL-3.0-only
// 原生私信：直连抖音网页 IM 后端 imapi.douyin.com（protobuf over HTTPS，只用登录 cookie 鉴权，不需要请求签名）。
// 信封与命令号参照 xianyulolo8/douyin-spark（MIT）的 douyin_im.py / spark.py；字段号经本机只读实测核对。
// 只做：会话列表、聊天记录、已读、置顶、免打扰、删除。发消息不走这里：抖音只认官方网页输入框发出的消息，见 DYChatPage。
import Foundation
import UIKit
import WebKit

// MARK: - 无 schema 的 protobuf 编解码

enum DYPB {
    typealias Fields = [Int: [Value]]
    enum Value {
        case int(UInt64)
        case bytes(Data)
        var int: UInt64? { if case .int(let v) = self { return v }; return nil }
        var data: Data? { if case .bytes(let d) = self { return d }; return nil }
        var string: String? { data.flatMap { String(data: $0, encoding: .utf8) } }
    }

    static func varint(_ v: UInt64) -> Data {
        var v = v, out = Data()
        repeat {
            var b = UInt8(v & 0x7f); v >>= 7
            if v != 0 { b |= 0x80 }
            out.append(b)
        } while v != 0
        return out
    }
    static func field(_ n: Int, _ v: UInt64) -> Data { varint(UInt64(n << 3)) + varint(v) }
    static func field(_ n: Int, _ d: Data) -> Data { varint(UInt64(n << 3 | 2)) + varint(UInt64(d.count)) + d }
    static func field(_ n: Int, _ s: String) -> Data { field(n, Data(s.utf8)) }

    static func decode(_ d: Data) -> Fields? {
        let b = [UInt8](d)
        var out: Fields = [:]
        var i = 0
        func readVarint() -> UInt64? {
            var shift: UInt64 = 0, v: UInt64 = 0
            while i < b.count, shift <= 63 {
                let x = b[i]; i += 1
                v |= UInt64(x & 0x7f) << shift
                if x & 0x80 == 0 { return v }
                shift += 7
            }
            return nil
        }
        parse: while i < b.count {
            guard let key = readVarint() else { break }
            let n = Int(key >> 3), wire = key & 7
            guard n > 0 else { break }
            switch wire {
            case 0: guard let v = readVarint() else { break parse }; out[n, default: []].append(.int(v))
            case 1: guard i + 8 <= b.count else { break parse }; out[n, default: []].append(.bytes(Data(b[i..<i + 8]))); i += 8
            case 2:
                guard let len = readVarint(), i + Int(len) <= b.count else { break parse }
                out[n, default: []].append(.bytes(Data(b[i..<i + Int(len)]))); i += Int(len)
            case 5: guard i + 4 <= b.count else { break parse }; out[n, default: []].append(.bytes(Data(b[i..<i + 4]))); i += 4
            default: break parse
            }
        }
        return out.isEmpty && !b.isEmpty ? nil : out
    }

    /// 只描述结构（字段号:线型），不含任何内容，供日志定位
    static func shape(_ d: Data) -> String {
        guard let f = decode(d) else { return "undecodable(\(d.count))" }
        return f.keys.sorted().map { k in
            let v = f[k]!.first!
            if case .int(let x) = v { return "\(k)=\(x < 100000 ? String(x) : "big")" }
            return "\(k):b\(v.data?.count ?? 0)"
        }.joined(separator: ",")
    }
}

extension DYPB.Fields {
    func int(_ n: Int) -> UInt64? { self[n]?.first?.int }
    func data(_ n: Int) -> Data? { self[n]?.first?.data }
    func string(_ n: Int) -> String? { self[n]?.first?.string }
    func sub(_ n: Int) -> DYPB.Fields? { data(n).flatMap(DYPB.decode) }
}

// MARK: - 数据

struct DYIMConversation: Equatable {
    let id: String          // 与网页 React 里的 conversation.id 一致（DYConversationRow.id = "conversation:" + id）
    let shortID: UInt64
    let type: Int           // 1 单聊 / 2 群聊
    let ticket: String      // 发消息要带的会话票据
    let name: String
    /// 以下字段来自 ConversationInfoV2（core_info=50 / setting_info=51）与 init 同步里的最后一条消息
    var avatar: String = ""         // 群头像（core_info.icon）
    var badge: Int = 0              // 未读角标（10 badge_count）
    var readBadge: Int = 0          // 已读到的角标（setting_info.read_badge_count）
    var pinned = false              // setting_info.stick_on_top
    var muted = false               // setting_info.mute
    var peerUID: UInt64 = 0         // 单聊对方 uid（会话 id 0:1:a:b 里不是自己的那个）
    var peerSec: String = ""        // 单聊对方 sec_uid（最后一条消息若由对方发出，取 sec_sender）
    var last: DYIMMessage?          // 最后一条消息
    var participants: [(uid: UInt64, sec: String)] = []
    var mode = 0                         // core_info.mode（16）：非 0 = 陌生人关系会话
    var coreExt: [String: String] = [:]  // core_info.ext（11）
    var settingExt: [String: String] = [:] // setting_info.ext（9）
    var onlySystem = true                // 随 init 下发的消息全是系统提示（或没有消息）

    /// 官方私信页主列表的过滤（照网页 IM 的 sortedConversationIdList）：
    /// 折叠会话进「折叠箱」、不是本 App 可见的不显示、「陌生人待回复」且只有系统提示的不显示
    var hiddenInMainList: Bool {
        if settingExt["a:s_is_folded"] == "1" { return true }
        if let apps = coreExt["a:visible_app_id"], !apps.isEmpty,
           !apps.split(separator: ",").map({ $0.trimmingCharacters(in: .whitespaces) }).contains("6383") { return true }
        if type == 1, mode != 0, onlySystem { return true }
        return false
    }
    static func == (a: DYIMConversation, b: DYIMConversation) -> Bool {
        a.id == b.id && a.ticket == b.ticket && a.badge == b.badge && a.readBadge == b.readBadge && a.pinned == b.pinned
            && a.muted == b.muted && a.last == b.last && a.name == b.name && a.avatar == b.avatar
    }
    var unread: Int { max(0, badge - readBadge) }
}

/// 抖音用户（私信头像 / 昵称）
struct DYIMUser: Codable, Equatable {
    let uid: String
    let sec: String
    let name: String
    let avatar: String
    /// 我是否关注对方（0 未关注 / 1 已关注 / 2 互关…）、对方是否关注我；同官方私信页 usersInfoStore 的字段。nil = 接口没给
    var follow: Int? = nil
    var follower: Int? = nil
}

enum DYIMError: LocalizedError {
    case noLogin, badResponse(String), rejected(String), unconfirmed
    /// 服务端对这次发送回了 `{"decision":"KICK"}`：之后这份登录会被作废（所有请求回 unexepcted session length）
    case sessionKicked
    var errorDescription: String? {
        switch self {
        case .noLogin: "未登录抖音"
        case .badResponse(let s): "消息加载失败（\(s)）"
        case .rejected(let s): "发送失败（\(s)）"
        case .unconfirmed: "可能已发送，请查看聊天记录"
        case .sessionKicked: "登录已失效，请重新登录"
        }
    }
}

struct DYIMStranger {
    let id: String
    let shortID: UInt64
    let unread: Int
    var last: DYIMMessage?
    var peerUID: UInt64 = 0
    var peerSec = ""
}

// MARK: - 客户端

@MainActor
final class DYNativeIM {
    static let shared = DYNativeIM()
    static let host = "https://imapi.douyin.com"
    enum Cmd: Int {
        case messages = 301, deleteConversation = 603, info = 610, deleteMessage = 701
        case setSetting = 921, strangerList = 1001, markRead = 2002, initSync = 2043
        /// 请求体在 RequestBody 里的字段号。多数与命令号相同；已读上报 V3（2002）仍用 mark_conversation_read_body（604），
        /// 陌生人会话列表（1001）用 get_stranger_conversation_body（1000）——照官方私信网页 IM SDK 的 protobuf 定义
        var bodyField: Int {
            switch self {
            case .markRead: 604
            case .strangerList: 1000
            default: rawValue
            }
        }
    }
    static let paths: [Cmd: String] = [.messages: "/v1/message/get_by_conversation",
                                       .info: "/v2/conversation/get_info_list", .initSync: "/v1/message/get_message_by_init",
                                       .deleteConversation: "/v1/conversation/delete", .deleteMessage: "/v1/message/delete",
                                       .setSetting: "/v1/conversation/set_setting_info", .markRead: "/v3/conversation/mark_read",
                                       .strangerList: "/v1/stranger/get_conversation_list"]

    private var seq = UInt64(10000 + Int(Date().timeIntervalSince1970) % 50000)
    var selfUID: UInt64 = 0
    /// 用登录账号已知的 uid 兜底。IM 响应里的 selfUID 是懒加载的，没学到时自己发的消息会被判成对方发的（跑到对面去）
    func seedSelf(_ uid: UInt64) { if selfUID == 0, uid > 0 { selfUID = uid } }
    /// 会话缓存（id → 会话），拿票据用
    private(set) var conversations: [String: DYIMConversation] = [:]

    /// 信封（cb_req.proto Request）。逐字段照官方私信网页抓包
    /// 1 cmd / 2 seq / 3 "0.1.8" / 4 "" / 5 refer=3 / 6 0 / 7 build / 8 body / 9 "0" / 11 douyin_pc / 14 "360000" /
    /// 15 headers（发送时 identity_security_* 在最前）/ 18 auth_type=1 / 21 douyin_web / 22 web_sdk。
    /// 环境字段与私信网页本身一致（UA = 网页 UA、browser_platform = navigator.platform、屏幕 = 真实尺寸、referer 空）。
    private func envelope(_ cmd: Cmd, _ payload: Data, identity: (token: String, deviceID: String)? = nil) -> Data {
        seq += 1
        let ua = DouyinWeb.userAgent
        let screen = UIScreen.main.bounds.size
        var meta: [(String, String)] = []
        if let identity {
            meta.append(("identity_security_token", #"{"token":"\#(identity.token)"}"#))
            meta.append(("identity_security_device_id", identity.deviceID))
            meta.append(("identity_security_aid", ""))
        }
        meta += [
            ("session_aid", "6383"), ("session_did", "0"), ("app_name", "douyin_pc"), ("priority_region", "cn"),
            ("user_agent", ua), ("cookie_enabled", "true"), ("browser_language", "zh-CN"),
            ("browser_platform", UIDevice.current.userInterfaceIdiom == .pad ? "MacIntel" : "iPhone"), ("browser_name", "Mozilla"),
            ("browser_version", String(ua.dropFirst("Mozilla/".count))), ("browser_online", "true"),
            ("screen_width", String(Int(screen.width))), ("screen_height", String(Int(screen.height))),
            ("referer", ""), ("timezone_name", "Asia/Shanghai"), ("deviceId", "0"), ("is-retry", "0"),
        ]
        var d = DYPB.field(1, UInt64(cmd.rawValue)) + DYPB.field(2, seq) + DYPB.field(3, "0.1.8") + DYPB.field(4, "")
        d += DYPB.field(5, 3) + DYPB.field(6, 0) + DYPB.field(7, "0d50935:feat/pc-im-group")
        d += DYPB.field(8, DYPB.field(cmd.bodyField, payload)) + DYPB.field(9, "0") + DYPB.field(11, "douyin_pc")
        d += DYPB.field(14, "360000")
        for (k, v) in meta { d += DYPB.field(15, DYPB.field(1, k) + DYPB.field(2, v)) }
        d += DYPB.field(18, 1) + DYPB.field(21, "douyin_web") + DYPB.field(22, "web_sdk")
        return d
    }

    /// 私信发送前要取的短时身份安全令牌（scene=web_im），缓存 240 秒。请求头逐项照私信网页抓包。
    private var identityCache: (token: String, deviceID: String, at: Date)?

    /// 换账号：会话票据、自己的 uid、身份令牌都属于上一个账号，全部作废
    func resetForAccountChange() {
        selfUID = 0
        conversations = [:]
        userCache = [:]
        followFresh = []
        userCacheLoaded = false
        identityCache = nil
    }
    /// 在隐藏网页（www.douyin.com）里发一个 XHR：网页安全 SDK 会像官方页面一样自动补票据签名、a_bogus、msToken。
    /// 私信服务认的是网页 SDK 那套设备身份（其私钥在网页里不可导出），所以发送必须经由它签名。
    /// 返回 (HTTP 状态, 响应字节, SDK 加的请求头名)。
    private func pageXHR(_ url: String, method: String, body: Data?, accept: String, extra: [String: String] = [:]) async throws -> (Int, Data, [String]) {
        // 优先私信网页（/chat，官方发私信的那一页：IM SDK 已初始化、长连接在线），没有再退到签名页
        let candidates = [DYChatPage.loadedWeb, DouyinBridge.primary?.web].compactMap { $0 }
        guard let web = candidates.first(where: { $0.url?.host == "www.douyin.com" }) else { throw DYIMError.rejected("网页未就绪") }
        DYLiveModel.log("DDNATIVEIM page=\(web.url?.path ?? "-")")
        let js = """
        const bin = b => { if (!b) return null; const s = atob(b); const u = new Uint8Array(s.length); for (let i = 0; i < s.length; i++) u[i] = s.charCodeAt(i); return u; };
        const enc = buf => { if (!buf) return ''; const u = new Uint8Array(buf); let s = ''; for (let i = 0; i < u.length; i++) s += String.fromCharCode(u[i]); return btoa(s); };
        const x = new XMLHttpRequest(); const names = [];
        // extra 里给定的票据头是「最终值」：安全 SDK 之后再设同名头一律改回、client-data 丢弃（照官方 IM SDK 实际发出的形态）
        const forced = {}; for (const [k, v] of Object.entries(extra || {})) if (/^bd-ticket-guard-/.test(k)) forced[k] = v;
        const lock = Object.keys(forced).length > 0;
        const set = x.setRequestHeader;
        x.setRequestHeader = function (k, v) {
          const n = String(k).toLowerCase(); names.push(n);
          if (lock && n === 'bd-ticket-guard-client-data') return;
          if (lock && n in forced) { if (this.__ddSet && this.__ddSet[n]) return; (this.__ddSet = this.__ddSet || {})[n] = 1; return set.call(this, k, forced[n]); }
          return set.apply(this, arguments);
        };
        return await new Promise(ok => {
          x.open(method, url, true); x.withCredentials = true; x.responseType = 'arraybuffer';
          x.setRequestHeader('accept', accept);
          for (const [k, v] of Object.entries(extra || {})) x.setRequestHeader(k, v);
          if (body) x.setRequestHeader('content-type', 'application/x-protobuf');
          x.onloadend = () => ok(JSON.stringify({ s: x.status, b: enc(x.response), h: names }));
          x.timeout = 15000; x.ontimeout = () => ok(JSON.stringify({ s: -2, b: '', h: names }));
          x.send(bin(body));
        });
        """
        let r = try await web.callAsyncJavaScript(js, arguments: ["url": url, "method": method, "body": body?.base64EncodedString() as Any, "accept": accept, "extra": extra], contentWorld: .page)
        guard let str = r as? String, let d = str.data(using: .utf8),
              let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { throw DYIMError.badResponse("页面请求无返回") }
        let status = o["s"] as? Int ?? -1
        let bytes = Data(base64Encoded: o["b"] as? String ?? "") ?? Data()
        let names = o["h"] as? [String] ?? []
        return (status, bytes, names)
    }

    /// 官方私信网页在原生扫码登录的会话下实际发出的票据头
    /// 公钥空、sign-type 0、没有 client-data——即「不带票据签名」。网页安全 SDK 若自行补签，用的是跟这次登录不匹配的网页密钥，
    /// 服务端判定异常直接作废登录。预先设好这几个头，SDK 看到已存在就不再补签。
    static let officialGuardHeaders: [String: String] = [
        "bd-ticket-guard-ree-public-key": "", "bd-ticket-guard-version": "2",
        "bd-ticket-guard-web-sign-type": "0", "bd-ticket-guard-web-version": "2",
    ]

    /// 身份令牌（经网页 SDK 签名）
    func identityTokenViaPage(force: Bool = false) async throws -> (token: String, deviceID: String) {
        let generation = AweClient.shared.generation
        if !force, let c = identityCache, Date().timeIntervalSince(c.at) < 240 { return (c.token, c.deviceID) }
        let trace = String(UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased().prefix(8))
        let pairs: [(String, String)] = [
            ("passport_jssdk_version", "4.2.3"), ("passport_jssdk_type", "lite"), ("is_from_ttaccountsdk", "1"), ("aid", "6383"),
            ("language", "zh"), ("scene", "web_im"), ("auto_retry_req", "0"), ("skip_verify", "false"),
            ("identity_token_force_get_tag", "0"), ("biz_trace_id", trace), ("id_token_version", "1.2.10"),
        ]
        // passport 接口的 msToken / a_bogus / csrf / trace 头是 passport SDK 自己加的（不经 XHR 钩子），这里照官方补齐
        let ck = await DYNativeCookies.load()
        guard generation == AweClient.shared.generation else { throw CancellationError() }
        var q = pairs
        if let ms = ck.map["msToken"], !ms.isEmpty { q.append(("msToken", ms)) }
        let qs = DYNative.query(q)
        let full = qs + "&a_bogus=" + DYNative.enc(DYABogus.sign(query: qs, userAgent: DouyinWeb.userAgent))
        var extra = Self.officialGuardHeaders
        extra["x-tt-passport-trace-id"] = trace
        if let csrf = ck.map["passport_csrf_token"] ?? ck.map["passport_csrf_token_default"], !csrf.isEmpty { extra["x-tt-passport-csrf-token"] = csrf }
        let (http, data, names) = try await pageXHR(DYNative.host + "/passport/safe/get_identity_security_token/?" + full,
                                                   method: "GET", body: nil, accept: "application/json, text/javascript", extra: extra)
        guard generation == AweClient.shared.generation else { throw CancellationError() }
        let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        let dd = o?["data"] as? [String: Any]
        let token = dd?["identity_security_token"] as? String ?? ""
        let did = dd.flatMap { $0["device_id"].map { "\($0)" } } ?? ""
        DYLiveModel.log("DDNATIVEIM identity via=page http=\(http) msg=\(o?["message"] as? String ?? "-") token=\(token.count) did=\(did.count) sdkHeaders=\(names.filter { $0.hasPrefix("bd-") || $0.hasPrefix("x-") }.joined(separator: ","))")
        guard !token.isEmpty else { throw DYIMError.rejected("身份令牌未下发") }
        identityCache = (token, did, Date())
        return (token, did)
    }

    /// 回包是一小段 JSON 且 decision 为 KICK（不是 protobuf）：服务端已把这份登录判为异常
    nonisolated static func isKickDecision(_ data: Data) -> Bool {
        guard data.count <= 128,
              let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let d = o["decision"] as? String else { return false }
        return d.uppercased() == "KICK"
    }

    /// 发命令（经网页 SDK 签名）。返回解出的顶层字段；网络/页面失败原样抛出。
    /// 发送消息要带身份令牌；删除会话等其它写命令 identity 传 nil。
    private func sendViaPage(_ cmd: Cmd, _ payload: Data, identity: (token: String, deviceID: String)?) async throws -> DYPB.Fields {
        // verifyFp / fp / msToken / a_bogus 由网页安全 SDK 自己补（抓包确认），这里不加，免得重复
        let url = Self.host + Self.paths[cmd]!
        let body = envelope(cmd, payload, identity: identity)
        let t0 = Date()
        let generation = AweClient.shared.generation
        let (http, data, names) = try await pageXHR(url, method: "POST", body: body, accept: "application/x-protobuf", extra: Self.officialGuardHeaders)
        guard generation == AweClient.shared.generation else { throw CancellationError() }
        DYLiveModel.log("DDNATIVEIM cmd=\(cmd.rawValue) via=page http=\(http) bytes=\(data.count) ms=\(Int(Date().timeIntervalSince(t0) * 1000)) sdkHeaders=\(names.filter { $0.hasPrefix("bd-") || $0.hasPrefix("x-") }.joined(separator: ","))")
        if data.count <= 64 { DYLiveModel.log("DDNATIVEIM cmd=\(cmd.rawValue) resp hex=\(data.map { String(format: "%02x", $0) }.joined()) shape=\(DYPB.shape(data))") }
        if http == 200, Self.isKickDecision(data) { throw DYIMError.sessionKicked }
        guard http == 200, let top = DYPB.decode(data) else { throw DYIMError.badResponse("HTTP \(http)") }
        let status = top.int(3) ?? 0
        let msg = String((top.string(4) ?? "").prefix(60)).filter { $0.isASCII }
        DYLiveModel.log("DDNATIVEIM cmd=\(cmd.rawValue) via=page status=\(status) msg=\(msg)")
        if status != 0 {
            if msg.lowercased().contains("session") { throw DYIMError.noLogin }
            throw DYIMError.rejected("\(status) \(msg)")
        }
        if let uid = top.int(13), uid > 0 { selfUID = uid }
        return top.sub(6)?.sub(cmd.bodyField) ?? [:]
    }

    /// 发一条命令。网络错误原样抛出（调用方据此区分「肯定没发」和「可能发了」）。
    private func call(_ cmd: Cmd, _ payload: Data, identity: (token: String, deviceID: String)? = nil, retried: Bool = false) async throws -> DYPB.Fields {
        let generation = AweClient.shared.generation
        let ck = await DYNativeCookies.load()
        guard generation == AweClient.shared.generation else { throw CancellationError() }
        guard !(ck.map["sessionid"] ?? "").isEmpty else { throw DYIMError.noLogin }
        var r = URLRequest(url: URL(string: Self.host + Self.paths[cmd]!)!)
        for (k, v) in ["Accept": "application/x-protobuf", "Content-Type": "application/x-protobuf",
                       "Origin": "https://www.douyin.com", "Referer": "https://www.douyin.com/",
                       "User-Agent": DYNative.userAgent, "Cookie": ck.header] { r.setValue(v, forHTTPHeaderField: k) }
        r.httpMethod = "POST"
        r.httpBody = envelope(cmd, payload, identity: identity)
        let t0 = Date()
        let (data, resp) = try await DYNative.session.data(for: r)
        guard generation == AweClient.shared.generation else { throw CancellationError() }
        let http = (resp as? HTTPURLResponse)?.statusCode ?? -1
        guard http == 200, let top = DYPB.decode(data) else {
            DYLiveModel.log("DDNATIVEIM cmd=\(cmd.rawValue) http=\(http) undecodable bytes=\(data.count) ctype=\((resp as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Type") ?? "-")")
            throw DYIMError.badResponse("HTTP \(http)")
        }
        let status = top.int(3) ?? 0
        let msg = top.string(4) ?? ""
        let safeMsg = String(msg.prefix(60)).filter { $0.isASCII }
        DYLiveModel.log("DDNATIVEIM cmd=\(cmd.rawValue) status=\(status) msg=\(safeMsg) ms=\(Int(Date().timeIntervalSince(t0) * 1000))")
        if status != 0 {
            // 网页发私信后抖音会换 sessionid，原生这次用的还是旧 cookie，才被判 session 异常。
            // 换上网页里的新 cookie 重试一次，真掉登录了第二次还会报，再抛 noLogin
            if msg.lowercased().contains("session") {
                let old = ck.map["sessionid"] ?? ""
                DYNativeCookies.invalidate()
                if !retried {
                    let fresh = await DYNativeCookies.load(maxAge: 0)
                    guard generation == AweClient.shared.generation else { throw CancellationError() }
                    if !(fresh.map["sessionid"] ?? "").isEmpty, fresh.map["sessionid"] != old {
                        DYLiveModel.log("DDNATIVEIM cmd=\(cmd.rawValue) session 过期，换新 cookie 重试")
                        return try await call(cmd, payload, identity: identity, retried: true)
                    }
                }
                throw DYIMError.noLogin
            }
            throw DYIMError.rejected("\(status) \(safeMsg)")
        }
        if let uid = top.int(13), uid > 0 { selfUID = uid }
        guard let inner = top.sub(6)?.sub(cmd.bodyField) else { return [:] }
        return inner
    }

    nonisolated private static func conversation(_ raw: Data) -> DYIMConversation? {
        guard let f = DYPB.decode(raw), let id = f.string(1), !id.isEmpty else { return nil }
        let core = f.sub(50), setting = f.sub(51)
        var c = DYIMConversation(id: id, shortID: f.int(2) ?? 0, type: Int(truncatingIfNeeded: f.int(3) ?? 0),
                                 ticket: f.string(4) ?? "", name: core?.string(5) ?? "")
        c.avatar = core?.string(7) ?? ""
        c.badge = Self.count(f.int(10) ?? 0)
        c.readBadge = Self.count(setting?.int(16) ?? 0)
        c.pinned = (setting?.int(7) ?? 0) != 0
        c.muted = (setting?.int(6) ?? 0) != 0
        c.mode = Int(truncatingIfNeeded: core?.int(16) ?? 0)
        c.coreExt = Self.map(core?[11])
        c.settingExt = Self.map(setting?[9])
        // first_page_participants（6）= ParticipantsPage{1: [Participant{1 user_id, 5 sec_uid}]}
        if let page = f.sub(6) {
            c.participants = (page[1] ?? []).compactMap { v in
                guard let p = v.data.flatMap(DYPB.decode), let uid = p.int(1) else { return nil }
                return (uid, p.string(5) ?? "")
            }
        }
        return c
    }

    /// MessageBody（字段号取自官方网页 IM SDK 的 protobuf 定义）
    nonisolated static func message(_ raw: Data) -> DYIMMessage? {
        guard let f = DYPB.decode(raw) else { return nil }
        var m = DYIMMessage(serverID: f.int(3) ?? 0, type: Int(truncatingIfNeeded: f.int(6) ?? 0), sender: f.int(7) ?? 0,
                            createdMS: f.int(10) ?? 0, content: f.string(8) ?? "")
        m.secSender = f.string(14) ?? ""
        m.index = f.int(4) ?? 0
        m.indexV2 = f.int(17) ?? 0
        m.status = Int(truncatingIfNeeded: f.int(12) ?? 0)
        m.ext = Self.map(f[9])
        m.clientID = m.ext["s:client_message_id"] ?? ""
        return m
    }

    /// protobuf map<string,string>（每项是 {1: key, 2: value}）
    nonisolated static func map(_ values: [DYPB.Value]?) -> [String: String] {
        var out: [String: String] = [:]
        for e in values ?? [] {
            guard let kv = e.data.flatMap(DYPB.decode), let k = kv.string(1) else { continue }
            out[k] = kv.string(2) ?? ""
        }
        return out
    }

    /// 单聊会话 id「0:1:<uidA>:<uidB>」里不是自己的那个 uid
    func peer(of conversationID: String) -> UInt64 {
        let parts = conversationID.split(separator: ":").compactMap { UInt64($0) }
        guard parts.count >= 4 else { return 0 }
        let a = parts[2], b = parts[3]
        return a == selfUID ? b : b == selfUID ? a : (selfUID == 0 ? 0 : a)
    }

    /// 全部会话（分页同步，最多 maxPages 页）
    func loadConversations(maxPages: Int = 20) async throws -> [DYIMConversation] {
        let generation = AweClient.shared.generation
        var out: [DYIMConversation] = [], seen = Set<String>()
        var cursor: UInt64 = 0
        for page in 0..<maxPages {
            // MessageByInitRequestBody：1 version / 2 page / 3 conv_limit / 4 msg_limit（同官方私信页）
            let payload = (cursor > 0 ? DYPB.field(1, cursor) : Data()) + DYPB.field(2, UInt64(page))
                + DYPB.field(3, 50) + DYPB.field(4, 5)
            let body = try await call(.initSync, payload)
            let raws = (body[1] ?? []).compactMap { $0.data }
            // protobuf 解析放后台：一页 50 个会话 × 5 条消息，主线程解析会在进私信页时卡一下
            let me = selfUID
            let decoded = await Task.detached(priority: .userInitiated) { () -> [(DYIMConversation, [DYIMMessage])] in
                raws.compactMap { raw -> (DYIMConversation, [DYIMMessage])? in
                    guard let entry = DYPB.decode(raw), let head = entry.data(1),
                          let c = Self.conversation(head) else { return nil }
                    return (c, (entry[2] ?? []).compactMap { $0.data.flatMap(Self.message) })
                }
            }.value
            guard generation == AweClient.shared.generation else { throw CancellationError() }
            for item in decoded {
                var c = item.0
                guard seen.insert(c.id).inserted else { continue }
                // 2 = 该会话随 init 下发的消息（可能多条、顺序不定）：取时间最新的一条
                let msgs = item.1
                let shown = msgs.filter { $0.visible(to: me) }
                if let last = shown.max(by: { $0.createdMS < $1.createdMS }) { c.last = last }
                c.onlySystem = !shown.contains { !$0.isSystem }
                if c.type == 1 {
                    c.peerUID = peer(of: c.id)
                    if let p = c.participants.first(where: { $0.uid == c.peerUID }), !p.sec.isEmpty { c.peerSec = p.sec }
                    else if let last = c.last, last.sender == c.peerUID, !last.secSender.isEmpty { c.peerSec = last.secSender }
                }
                out.append(c)
            }
            let more = body.int(2) ?? 0
            cursor = body.int(3) ?? 0
            if more == 0 || cursor == 0 { break }
        }
        for c in out { conversations[c.id] = c }
        return out
    }

    /// 取一个会话（缓存没有就刷一遍列表）
    func conversation(_ id: String) async throws -> DYIMConversation? {
        if let c = conversations[id] { return c }
        _ = try await loadConversations()
        return conversations[id]
    }

    /// 某会话最近 limit 条消息（新→旧）
    func recentMessages(_ c: DYIMConversation, limit: Int = 30) async throws -> [DYIMMessage] {
        try await messagePage(c, before: 0, limit: limit).messages
    }

    /// 一页消息（新→旧）。before = 0 取最新一页；否则取 index_in_conversation 小于它的更早一页。
    /// MessagesInConversationRequestBody：1 conversation_id / 2 type / 3 short_id / 4 direction（0 旧）/ 5 anchor_index / 6 limit
    func messagePage(_ c: DYIMConversation, before: UInt64, limit: Int = 30) async throws -> (messages: [DYIMMessage], hasMore: Bool, next: UInt64) {
        let payload = DYPB.field(1, c.id) + DYPB.field(2, UInt64(c.type)) + DYPB.field(3, c.shortID)
            + DYPB.field(4, 0) + DYPB.field(5, before) + DYPB.field(6, UInt64(limit))
        let body = try await call(.messages, payload)
        let list = (body[1] ?? []).compactMap { $0.data.flatMap(Self.message) }
        let next = body.int(2) ?? (list.map(\.index).min() ?? 0)
        return (list, (body.int(3) ?? 0) != 0, next)
    }

    // MARK: 用户资料（头像 / 昵称）

    private var userCache: [String: DYIMUser] = [:]
    private var userCacheLoaded = false
    /// 本次启动已从接口拿到关注关系的 uid
    private var followFresh = Set<String>()
    private static var userCacheURL: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("im-users.json")
    }
    func cachedUser(uid: UInt64) -> DYIMUser? {
        loadUserCache()
        return userCache[String(uid)]
    }
    private func loadUserCache() {
        guard !userCacheLoaded else { return }
        userCacheLoaded = true
        if let d = try? Data(contentsOf: Self.userCacheURL), let list = try? JSONDecoder().decode([DYIMUser].self, from: d) {
            for u in list { userCache[u.uid] = u }
        }
    }
    private func saveUserCache() {
        if let d = try? JSONEncoder().encode(Array(userCache.values)) { try? d.write(to: Self.userCacheURL, options: .atomic) }
    }

    /// 批量补头像昵称：先查缓存（按 uid），缺的走网页版 im/user/info（同官方私信页：按 sec_uid 批量，原生签名直连）
    /// people: (uid, sec_uid)；返回 uid → 用户
    func users(_ people: [(uid: UInt64, sec: String)], bridge: DouyinBridge, refresh: Bool = false) async -> [String: DYIMUser] {
        loadUserCache()
        let generation = AweClient.shared.generation
        var secOf: [String: String] = [:]
        for p in people where p.uid > 0 && !p.sec.isEmpty { secOf[String(p.uid)] = p.sec }
        // 缺资料、或旧缓存里没有关注关系的都重查（关注关系每次启动重查一次）
        let missing = secOf.filter { refresh || userCache[$0.key]?.follow == nil || !followFresh.contains($0.key) }.map(\.value)
        var changed = false
        for chunk in stride(from: 0, to: missing.count, by: 20).map({ Array(missing[$0..<min($0 + 20, missing.count)]) }) {
            do {
                guard generation == AweClient.shared.generation else { return [:] }
                let got = try await bridge.imUserInfo(secs: chunk)
                guard generation == AweClient.shared.generation else { return [:] }
                for u in got {
                    let uid = u.uid.isEmpty ? secOf.first(where: { $0.value == u.sec })?.key ?? "" : u.uid
                    guard !uid.isEmpty else { continue }
                    userCache[uid] = DYIMUser(uid: uid, sec: u.sec, name: u.name, avatar: u.avatar, follow: u.follow, follower: u.follower)
                    if u.follow != nil { followFresh.insert(uid) }
                    changed = true
                }
                DYLiveModel.log("DDNATIVEIM users want=\(chunk.count) got=\(got.count) follow=\(got.filter { $0.follow != nil }.count) followed=\(got.filter { ($0.follow ?? 0) > 0 }.count)")
            } catch { DYLiveModel.log("DDNATIVEIM users fail \(error.localizedDescription)") }
        }
        if changed { saveUserCache() }
        var out: [String: DYIMUser] = [:]
        for p in people { if let u = userCache[String(p.uid)] { out[String(p.uid)] = u } }
        return out
    }

    /// 刷新单个会话（拿最新发送票据）
    private func refresh(_ c: DYIMConversation) async throws -> DYIMConversation {
        let body = try await call(.info, DYPB.field(1, DYPB.field(1, c.id) + DYPB.field(2, c.shortID) + DYPB.field(3, UInt64(c.type))))
        guard let raw = body.data(1), let fresh = Self.conversation(raw), fresh.id == c.id, !fresh.ticket.isEmpty else {
            throw DYIMError.badResponse("会话信息")
        }
        conversations[c.id] = fresh
        return fresh
    }

    /// 删除会话（官方私信页 MarkConversationDelete：cmd 603 / v1/conversation/delete，
    /// DeleteConversationRequestBody：1 id / 2 short_id / 3 type / 4 last_message_index / 6 badge_count）。
    /// 不再靠隐藏网页里模拟右键菜单——会话列表走原生后，网页虚拟列表里常常没有那一行，菜单点不到。
    /// 服务端明确答复 status=0 才算删掉；先不带身份令牌，被拒再带令牌重试一次。
    func deleteConversation(_ conversationID: String) async throws {
        guard let c = try await conversation(conversationID) else { throw DYIMError.badResponse("找不到会话") }
        let payload = DYPB.field(1, c.id) + DYPB.field(2, c.shortID) + DYPB.field(3, UInt64(c.type))
            + DYPB.field(4, c.last?.index ?? 0) + DYPB.field(6, UInt64(max(0, c.badge)))
        do {
            _ = try await sendViaPage(.deleteConversation, payload, identity: nil)
        } catch DYIMError.rejected(let why) {
            DYLiveModel.log("DDNATIVEIM delete reject=\(why) retry-with-identity")
            let identity = try await identityTokenViaPage()
            _ = try await sendViaPage(.deleteConversation, payload, identity: identity)
        }
        conversations.removeValue(forKey: c.id)
    }

    /// 写命令经网页 SDK 签名发出；被拒再带身份令牌重试一次（同删除会话）
    private func writeViaPage(_ cmd: Cmd, _ payload: Data) async throws -> DYPB.Fields {
        do {
            return try await sendViaPage(cmd, payload, identity: nil)
        } catch DYIMError.rejected(let why) {
            DYLiveModel.log("DDNATIVEIM cmd=\(cmd.rawValue) reject=\(why) retry-with-identity")
            let identity = try await identityTokenViaPage()
            return try await sendViaPage(cmd, payload, identity: identity)
        }
    }

    /// 刷新会话设置（置顶 / 免打扰 / 角标），保留列表同步带来的最后一条消息
    func freshConversation(_ id: String) async throws -> DYIMConversation {
        guard let c = try await conversation(id) else { throw DYIMError.badResponse("找不到会话") }
        var fresh = try await refresh(c)
        if fresh.last == nil { fresh.last = c.last }
        if fresh.participants.isEmpty { fresh.participants = c.participants }
        fresh.peerUID = c.peerUID; fresh.peerSec = c.peerSec
        conversations[c.id] = fresh
        return fresh
    }

    /// 置顶 / 免打扰（官方 SetConversationSettingHandler：cmd 921 / v1/conversation/set_setting_info，
    /// SetConversationSettingInfoRequestBody：1 id / 2 short_id / 3 type / 4 set_stick_on_top / 5 set_mute）
    func setConversationSetting(_ id: String, pin: Bool? = nil, mute: Bool? = nil) async throws {
        guard let c = try await conversation(id) else { throw DYIMError.badResponse("找不到会话") }
        var payload = DYPB.field(1, c.id) + DYPB.field(2, c.shortID) + DYPB.field(3, UInt64(c.type))
        if let pin { payload += DYPB.field(4, pin ? 1 : 0) }
        if let mute { payload += DYPB.field(5, mute ? 1 : 0) }
        _ = try await writeViaPage(.setSetting, payload)
        if let pin { conversations[c.id]?.pinned = pin }
        if let mute { conversations[c.id]?.muted = mute }
        DYLiveModel.log("DDNATIVEIM setting ok pin=\(pin.map { $0 ? 1 : 0 } ?? -1) mute=\(mute.map { $0 ? 1 : 0 } ?? -1)")
    }

    /// 已读上报（官方 MarkConversationReadHandler：cmd 2002 / v3/conversation/mark_read，请求体 mark_conversation_read_body）。
    /// 1 id / 2 short_id / 3 type / 4 read_message_index / 5 conv_unread_count / 7 read_message_index_v2 /
    /// 8 read_badge_count / 9 ticket / 10 server_message_id
    func markRead(_ id: String, last seen: DYIMMessage?) async throws {
        let c = try await freshConversation(id)
        let last = [seen, c.last].compactMap { $0 }.filter { $0.serverID > 0 }.max { $0.index < $1.index }
        guard let last, last.index > 0 else { throw DYIMError.badResponse("没有可上报的消息") }
        var payload = DYPB.field(1, c.id) + DYPB.field(2, c.shortID) + DYPB.field(3, UInt64(c.type))
        payload += DYPB.field(4, last.index) + DYPB.field(5, 0)
        if last.indexV2 > 0 { payload += DYPB.field(7, last.indexV2) }
        payload += DYPB.field(8, UInt64(max(0, c.badge))) + DYPB.field(9, c.ticket) + DYPB.field(10, last.serverID)
        _ = try await sendViaPage(.markRead, payload, identity: nil)
        conversations[c.id]?.readBadge = c.badge
        DYLiveModel.log("DDNATIVEIM mark-read ok badge=\(c.badge)")
    }

    /// 删除一条消息（只从自己这边删，官方 sendDeleteMsgRequest：cmd 701 / v1/message/delete，
    /// DeleteMessageRequestBody：1 id / 2 short_id / 3 type / 4 message_id）
    func deleteMessage(_ id: String, serverID: UInt64) async throws {
        guard serverID > 0, let c = try await conversation(id) else { throw DYIMError.badResponse("找不到会话") }
        let payload = DYPB.field(1, c.id) + DYPB.field(2, c.shortID) + DYPB.field(3, UInt64(c.type)) + DYPB.field(4, serverID)
        _ = try await writeViaPage(.deleteMessage, payload)
        DYLiveModel.log("DDNATIVEIM delete-msg ok")
    }

    /// 陌生人会话列表（只读，cmd 1001 / v1/stranger/get_conversation_list，请求体字段 1000：1 cursor / 2 count / 3 show_total_unread；
    /// 回应：1 next_cursor / 2 has_more / 3 total_unread / 4 StrangerConversation[1 short_id / 2 unread / 3 last_message / 4 id / 5 participants]）
    /// 服务端计数转 Int：负数（-1 = 未知）当 0，过大夹到 99_999，不触发越界崩溃
    nonisolated static func count(_ v: UInt64) -> Int {
        let n = Int(truncatingIfNeeded: v)
        return n < 0 ? 0 : min(n, 99_999)
    }

    func strangerConversations(maxPages: Int = 3) async throws -> (items: [DYIMStranger], total: Int) {
        var out: [DYIMStranger] = []
        var cursor: UInt64 = 0
        var total = 0
        for page in 0..<maxPages {
            let body: DYPB.Fields
            do { body = try await call(.strangerList, DYPB.field(1, cursor) + DYPB.field(2, 50) + DYPB.field(3, 1)) }
            catch {
                // 翻页紧跟着第一页常被回 409 限流：已经拿到的先用，不整张表退回网页
                guard page > 0 else { throw error }
                DYLiveModel.log("DDNATIVEIM stranger page=\(page) fail \(error) keep=\(out.count)")
                break
            }
            // 翻页的回应里总未读可能是 -1（varint 解成 UInt64.max），Int(_:) 遇到越界会直接崩，一律按截断转再夹住
            if let t = body.int(3) { total = Self.count(t) }
            for v in body[4] ?? [] {
                guard let f = v.data.flatMap(DYPB.decode), let id = f.string(4), !id.isEmpty else { continue }
                var s = DYIMStranger(id: id, shortID: f.int(1) ?? 0, unread: Self.count(f.int(2) ?? 0))
                s.last = f.data(3).flatMap(Self.message)
                let people = (f[5] ?? []).compactMap { p -> (UInt64, String)? in
                    guard let pf = p.data.flatMap(DYPB.decode), let uid = pf.int(1) else { return nil }
                    return (uid, pf.string(5) ?? "")
                }
                let other = people.first { $0.0 != selfUID } ?? (peer(of: id), "")
                s.peerUID = other.0
                s.peerSec = other.1.isEmpty ? (s.last.flatMap { $0.sender == other.0 ? $0.secSender : nil } ?? "") : other.1
                out.append(s)
            }
            guard (body.int(2) ?? 0) != 0, let next = body.int(1), next != cursor else { break }
            cursor = next
        }
        DYLiveModel.log("DDNATIVEIM stranger n=\(out.count) total=\(total)")
        return (out, total)
    }
}
