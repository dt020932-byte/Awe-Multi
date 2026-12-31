// SPDX-License-Identifier: GPL-3.0-only

@main
struct PlaybackSeekTests {
    static func main() {
        var seeks = PlaybackSeekQueue()
        let first = seeks.submit(1, final: false)!
        precondition(seeks.submit(8, final: false) == nil)
        precondition(seeks.submit(12, final: false) == nil)
        let latest = seeks.complete(first)!
        precondition(latest.time == 12 && !latest.final)
        precondition(seeks.submit(12, final: false) == nil)
        print("PASS preview coalesces to the latest target")

        precondition(seeks.submit(20, final: false) == nil)
        let final = seeks.submit(22, final: true)!
        precondition(final.time == 22 && final.final)
        precondition(seeks.complete(latest) == nil && seeks.active == final)
        precondition(seeks.complete(final) == nil && seeks.active == nil)
        print("PASS final seek replaces both in-flight and queued previews")

        let stale = seeks.submit(12, final: false)!
        precondition(seeks.submit(20, final: false) == nil)
        seeks.reset()
        precondition(seeks.active == nil)
        let nextVideo = seeks.submit(12, final: false)!
        precondition(seeks.complete(stale) == nil && seeks.active == nextVideo)
        precondition(seeks.complete(nextVideo) == nil && seeks.active == nil)
        print("PASS cancellation ignores callbacks from the previous gesture")

        let previousFinal = seeks.submit(22, final: true)!
        precondition(seeks.submit(22, final: false) == nil)
        let nextPreview = seeks.complete(previousFinal)!
        precondition(nextPreview.time == previousFinal.time && !nextPreview.final)
        print("PASS a new drag can start as the previous final seek completes")

        precondition(PlaybackSeekQueue.target(-20, duration: 30) == 0)
        precondition(PlaybackSeekQueue.target(12, duration: 30) == 12)
        let nearEnd = PlaybackSeekQueue.target(30, duration: 30)!
        precondition(nearEnd < 30 && nearEnd > 29.9)
        precondition(PlaybackSeekQueue.target(1, duration: 0) == nil)
        precondition(PlaybackSeekQueue.target(.nan, duration: 30) == nil)
        precondition(PlaybackSeekQueue.target(1, duration: .infinity) == nil)
        print("PASS seek range excludes invalid times and the end boundary")
    }
}
