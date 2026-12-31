// SPDX-License-Identifier: GPL-3.0-only

/// AVPlayer 一次只处理一个预览位置。手指继续移动时，只保留最新位置。
struct PlaybackSeekQueue {
    struct Request: Equatable, Sendable {
        let serial: UInt64
        let time: Double
        let final: Bool
    }

    private var serial: UInt64 = 0
    private var pending: Request?
    private(set) var active: Request?

    mutating func submit(_ time: Double, final: Bool) -> Request? {
        if !final, time == (pending ?? active)?.time, (pending ?? active)?.final == false { return nil }
        serial &+= 1
        let request = Request(serial: serial, time: time, final: final)
        if !final, active != nil {
            pending = request
            return nil
        }
        // 松手的位置优先，过期的预览不能挡住最终定位。
        pending = nil
        active = request
        return request
    }

    mutating func complete(_ request: Request) -> Request? {
        guard active == request else { return nil }
        active = pending
        pending = nil
        return active
    }

    mutating func reset() {
        active = nil
        pending = nil
    }

    static func target(_ time: Double, duration: Double) -> Double? {
        guard time.isFinite, duration.isFinite, duration > 0 else { return nil }
        // 片尾时刻本身没有帧，预览要停在最后一帧附近。
        return min(max(time, 0), max(duration - 1.0 / 30, 0))
    }
}
