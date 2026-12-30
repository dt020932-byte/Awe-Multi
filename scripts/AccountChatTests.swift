// SPDX-License-Identifier: GPL-3.0-only
// 离线回归测试。只需 Foundation，不加载 App 或联系服务器。
import Foundation

@main
struct AccountChatTests {
    static func main() throws {
        let a = AccountBook.legacy, b = UUID(), c = UUID()
        var book = AccountBook()
        precondition(book.active == a && book.accounts.isEmpty)
        book.register(a)
        book.register(a)
        precondition(book.identify(a, secUID: "A", name: "同名", avatar: nil) == nil)
        book.register(b)
        precondition(book.identify(b, secUID: "B", name: "同名", avatar: nil) == nil)
        precondition(book.accounts.count == 2 && book.active == b)
        let saved = try JSONEncoder().encode(book)
        let loaded = try JSONDecoder().decode(AccountBook.self, from: saved)
        precondition(loaded == book)
        _ = book.identify(a, secUID: "B", name: "旧请求", avatar: nil)
        precondition(loaded == book)
        book.register(c)
        precondition(book.identify(c, secUID: "A", name: "新名", avatar: nil) == a)
        precondition(book.accounts.map(\.id) == [b, c])
        book.remove(b)
        precondition(book.active == c && book.accounts.map(\.id) == [c])
        print("PASS 账号注册、持久化、过期回调、重复登录和移除")

        typealias M = DYIMMessage
        let text = #"{"aweType":700,"text":"收到"}"#
        func msg(_ id: UInt64, sender: UInt64 = 1, time: UInt64 = 10000, content: String? = nil) -> M {
            M(serverID: id, type: 7, sender: sender, createdMS: time, content: content ?? text)
        }
        func merge(_ before: [M], _ incoming: [M]) -> [M] {
            M.reconcile(before, incoming: incoming, me: 1, peer: 2)
        }
        var first = msg(0), second = msg(0, time: 10020)
        first.clientID = "a"; first.status = M.sendUnconfirmed
        second.clientID = "b"; second.status = M.sending
        let known = msg(8), reply = msg(9, time: 10500)
        let once = merge([known, first, second], [known, reply, reply])
        precondition(once.count == 3 && once.contains(second) && !once.contains(first))
        precondition(merge(once, [reply]) == once)
        let twice = merge(once, [msg(10, time: 11000)])
        precondition(twice.map(\.serverID) == [8, 9, 10])
        var failed = first; failed.status = M.sendFailed
        precondition(merge([failed], [reply]).contains(failed))
        precondition(merge([first], [msg(1, sender: 2), msg(2, time: 500), msg(3, time: 140000)]).contains(first))
        var restricted = reply; restricted.ext["s:visible"] = "1"
        let pending = merge([first], [restricted])
        precondition(pending.count == 1 && pending.first?.status == M.sendUnconfirmed)
        precondition(merge(pending, [reply]) == [reply])
        precondition(M.reconcile([first], incoming: [restricted], me: 1, peer: nil) == [restricted])
        print("PASS 同文连发、重复轮询、迟到回执、可见范围、失败保留")

        var image = msg(0, content: #"{"aweType":2702}"#)
        image.clientID = "image"; image.status = M.sending
        let photo = msg(11, time: 10200, content: #"{"aweType":2701,"text":"[图片]"}"#)
        precondition(merge([first, image], [photo]) == [first, photo])
        let post = msg(12, content: #"{"aweType":800,"itemId":"12","text":"收到"}"#)
        precondition(merge([first], [post]).contains(first))
        guard case .video(let id, _, _, _, _, _) = post.body, id == "12" else { fatalError() }
        print("PASS 图片回执与视频卡片识别")
    }
}
