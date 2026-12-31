// SPDX-License-Identifier: GPL-3.0-only
import Foundation

@main
struct ReleaseUpdateTests {
    static func main() {
        let path = "/dt020932-byte/Awe-Multi/releases/tag/v1.2.2"
        precondition(AweMultiRelease.latest.path == "/dt020932-byte/Awe-Multi/releases/latest")
        precondition(AweMultiRelease.tag(from: path) == "v1.2.2")
        precondition(AweMultiRelease.tag(from: "https://github.com" + path) == "v1.2.2")
        precondition(AweMultiRelease.tag(from: "https://example.com" + path) == nil)
        precondition(AweMultiRelease.tag(from: "/huami1314/Awe/releases/tag/v1.2.2") == nil)
        precondition(AweMultiRelease.tag(from: "/dt020932-byte/Awe-Multi/releases/tag/awe-multi-1.1.2") == nil)
        let name = AweMultiRelease.packageName("1.2.2")
        precondition(name == "Awe-Multi-1.2.2-unsigned.ipa")
        precondition(AweMultiRelease.asset("v1.2.2", name).absoluteString == "https://github.com/dt020932-byte/Awe-Multi/releases/download/v1.2.2/" + name)
        print("PASS updater accepts only tags from the Awe Multi release page")

        let sourceDigest = String(repeating: "a", count: 64)
        let ipaDigest = String(repeating: "b", count: 64)
        let manifest = "\(sourceDigest)  Awe-Multi-1.2.2-source.zip\r\n\(ipaDigest) *\(name)\r\n"
        precondition(AweMultiRelease.checksum(in: manifest, for: name) == ipaDigest)
        precondition(AweMultiRelease.checksum(in: "bad  " + name, for: name) == nil)
        precondition(AweMultiRelease.checksum(in: manifest, for: "Awe.ipa") == nil)
        print("PASS updater reads the checksum belonging to the IPA")
    }
}
