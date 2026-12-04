// HouseholdCloudWayInTests.swift
// The bytes that say how a shelf is reached. They are inside signed roster statements and come from other
// people, so the layout is frozen and nothing that is not one is followed.

@testable import CloudKitSync
import FernletDomainModel
import Foundation
import Testing

@Suite struct HouseholdCloudWayInTests {
    private let zone = "hh-" + String(repeating: "a", count: 32)
    private let link = "https://www.icloud.com/share/0abc#x"

    private func wayIn(_ owner: String = "_rae", zone: String? = nil, link: String? = nil) -> HouseholdCloudWayIn? {
        HouseholdCloudWayIn(owner: owner, zone: zone ?? self.zone, link: link ?? self.link)
    }

    /// The bytes of a way in made by hand, whatever is in it.
    private func bytes(_ version: UInt8, _ fields: [Data], then tail: Data = Data()) -> Data {
        var out = Data([version])
        for field in fields { out += Data([UInt8(field.count >> 8), UInt8(field.count & 0xff)]) + field }
        return out + tail
    }

    private func bytes(_ version: UInt8, _ fields: [String]) -> Data { bytes(version, fields.map { Data($0.utf8) }) }

    @Test func theLayoutIsFrozen() throws {
        let made = try #require(wayIn())
        let hex = made.bytes.map { String(format: "%02x", $0) }.joined()
        let frozen = "01" + "0004" + "5f726165" + "0023" + "68682d" + String(repeating: "61", count: 32)
            + "0023" + "68747470733a2f2f7777772e69636c6f75642e636f6d2f73686172652f306162632378"
        #expect(hex == frozen)
    }

    @Test func whatItWritesItReadsBack() throws {
        let made = try #require(wayIn("_" + String(repeating: "0f", count: 16)))
        #expect(HouseholdCloudWayIn(made.bytes) == made)
        #expect(made.sharedZone == HouseholdCloudZone(name: zone, owner: made.owner))
        // Data that does not begin at zero is read the same.
        let slice = (Data([9, 9]) + made.bytes).dropFirst(2)
        #expect(HouseholdCloudWayIn(slice) == made)
        #expect(HouseholdCloudWayIn.owner(in: slice) == made.owner)
    }

    @Test func nothingCutShortIsOne() throws {
        let whole = try #require(wayIn()).bytes
        for count in 0 ..< whole.count { #expect(HouseholdCloudWayIn(whole.prefix(count)) == nil, "\(count) bytes") }
        #expect(HouseholdCloudWayIn(nil) == nil)
    }

    @Test func nothingWithMoreAtTheEndIsOne() throws {
        let whole = try #require(wayIn()).bytes
        #expect(HouseholdCloudWayIn(whole + Data([0])) == nil)
        #expect(HouseholdCloudWayIn(whole + whole) == nil)
        #expect(HouseholdCloudWayIn(bytes(1, ["_rae", zone, link, "more"])) == nil)
    }

    @Test func aLengthThatRunsPastTheEndIsRefused() {
        let longOwner = Data([1, 0xff, 0xff]) + Data("_rae".utf8)
        #expect(HouseholdCloudWayIn(longOwner) == nil)
        #expect(HouseholdCloudWayIn.owner(in: longOwner) == nil)
        let longLink = bytes(1, ["_rae", zone]) + Data([0xff, 0xff]) + Data(link.utf8)
        #expect(HouseholdCloudWayIn(longLink) == nil)
        #expect(HouseholdCloudWayIn.owner(in: longLink) == "_rae")
    }

    @Test func aLaterVersionIsNotUsedButStillNamesItsOwner() {
        for version in [UInt8(2), 3, 255] {
            let plain = bytes(version, ["_rae", zone, link])
            #expect(HouseholdCloudWayIn(plain) == nil)
            #expect(HouseholdCloudWayIn.owner(in: plain) == "_rae")
            #expect(HouseholdCloudWayIn.owner(in: bytes(version, ["_rae"])) == "_rae")
            #expect(HouseholdCloudWayIn.owner(in: bytes(version, ["_rae", "x", "y", "z", "w"])) == "_rae")
            #expect(HouseholdCloudWayIn.owner(in: bytes(version, [Data("_rae".utf8)], then: Data([0xff, 0xff, 0x00]))) == "_rae")
        }
    }

    @Test func versionNothingNamesNobody() {
        #expect(HouseholdCloudWayIn(bytes(0, ["_rae", zone, link])) == nil)
        #expect(HouseholdCloudWayIn.owner(in: bytes(0, ["_rae", zone, link])) == nil)
        #expect(HouseholdCloudWayIn.owner(in: Data()) == nil)
        #expect(HouseholdCloudWayIn.owner(in: nil) == nil)
        #expect(HouseholdCloudWayIn.owner(in: Data([1])) == nil)
        #expect(HouseholdCloudWayIn.owner(in: Data([1, 0])) == nil)
    }

    @Test func anOwnerIsAPrintableNameOfAtMost255Bytes() {
        #expect(wayIn(String(repeating: "x", count: 255)) != nil)
        for owner in ["", String(repeating: "x", count: 256), "ra e", "rae\n", "ra\u{e9}", "\u{7f}rae", "r\u{0}ae"] {
            #expect(wayIn(owner) == nil, "\(owner.debugDescription)")
            #expect(HouseholdCloudWayIn(bytes(1, [owner, zone, link])) == nil)
            #expect(HouseholdCloudWayIn.owner(in: bytes(2, [owner])) == nil)
        }
    }

    @Test func onlyAShelfsZoneIsOne() {
        let digits = String(repeating: "a", count: 32)
        for name in ["", "hh-", digits, "ho-" + digits, "hb-" + digits, "HH-" + digits, "hh-" + digits.uppercased(), "hh-" + digits.dropLast(),
                     "hh-" + digits + "a", "hh-" + digits.dropLast() + "g", "hh-" + digits.dropLast(2) + "é", "_defaultZone", " hh-" + digits] {
            #expect(wayIn(zone: name) == nil, "\(name)")
            #expect(HouseholdCloudWayIn(bytes(1, ["_rae", name, link])) == nil)
        }
        #expect(wayIn(zone: "hh-0123456789abcdef0123456789abcdef") != nil)
    }

    @Test(arguments: ["https://www.icloud.com/share/0a", "https://icloud.com/share/0a", "https://share.icloud.com/0a",
                      "https://WWW.iCloud.COM/share/0a", "https://www.icloud.com.cn/share/0a", "https://icloud.com.cn/share/0a"])
    func applesOwnShareLinksAreFollowed(link: String) {
        #expect(wayIn(link: link)?.link == link)
        #expect(HouseholdCloudWayIn(bytes(1, ["_rae", zone, link]))?.link == link)
    }

    /// No link yet is allowed: a shelf not shared yet (review finding: by record id, the person still
    /// reads the others). Anything else that is not Apple's own share link is refused.
    @Test func aWayInWithNoLinkYetNamesItsOwnerAndZone() {
        let way = wayIn(link: "")
        #expect(way?.owner == "_rae" && way?.zone == zone && way?.link == "")
        #expect(HouseholdCloudWayIn(way?.bytes) == way)
    }

    @Test(arguments: ["http://www.icloud.com/share/0a", "www.icloud.com/share/0a", "https:///share/0a", "https://evil.com/share/0a",
                      "https://evilicloud.com/share/0a", "https://icloud.com.evil.com/share/0a", "https://www.icloud.com@evil.com/0a",
                      "https://evil.com/?x=.icloud.com", "https://evil.com#.icloud.com", "https://evil.com/.icloud.com", "https://xicloud.com.cn/0a",
                      "https://icloud.com.cn.evil.cn/0a", "javascript:alert(1)//icloud.com", "fernlet://icloud.com/0a", "https://icloud.co/0a",
                      "https://www.icloud.com./share/0a", "https://[::1]/icloud.com", "file:///icloud.com", "https://127.0.0.1/icloud.com"])
    func noOtherLinkIsFollowed(link: String) {
        #expect(wayIn(link: link) == nil)
        #expect(HouseholdCloudWayIn(bytes(1, ["_rae", zone, link])) == nil)
        // Who it is about is still known.
        #expect(HouseholdCloudWayIn.owner(in: bytes(1, ["_rae", zone, link])) == "_rae")
    }

    @Test func aLinkIsAtMost600Bytes() {
        let stem = "https://www.icloud.com/share/"
        #expect(wayIn(link: stem + String(repeating: "x", count: 600 - stem.utf8.count)) != nil)
        #expect(wayIn(link: stem + String(repeating: "x", count: 601 - stem.utf8.count)) == nil)
    }

    @Test func nothingOver1KBIsLookedAt() throws {
        let tail = { (count: Int) in Data(repeating: 7, count: count) }
        let small = bytes(2, ["_rae"])
        #expect(HouseholdCloudWayIn.owner(in: small + tail(1024 - small.count)) == "_rae")
        #expect(HouseholdCloudWayIn.owner(in: small + tail(1025 - small.count)) == nil)
        #expect(HouseholdCloudWayIn(bytes(1, ["_rae", zone, link]) + tail(1024)) == nil)
        // The longest one there can be fits.
        let stem = "https://www.icloud.com/share/"
        let longest = try #require(wayIn(String(repeating: "x", count: 255), link: stem + String(repeating: "x", count: 600 - stem.utf8.count)))
        #expect(longest.bytes.count <= HouseholdCloudLimits.maxWayInBytes)
        #expect(HouseholdCloudWayIn(longest.bytes) == longest)
    }

    @Test func bytesThatAreNotTextAreRefused() {
        let bad = Data([0xff, 0xfe, 0x80])
        #expect(HouseholdCloudWayIn(bytes(1, [bad, Data(zone.utf8), Data(link.utf8)])) == nil)
        #expect(HouseholdCloudWayIn.owner(in: bytes(1, [bad])) == nil)
        #expect(HouseholdCloudWayIn(bytes(1, [Data("_rae".utf8), Data(zone.utf8), Data("https://icloud.com/".utf8) + bad])) == nil)
    }

    @Test func twoWaysInAreOneAccountsOnlyWhenBothNameTheSameOwner() throws {
        let one = try #require(wayIn()).bytes
        let moved = try #require(wayIn(zone: "hh-" + String(repeating: "b", count: 32), link: "https://icloud.com/share/other")).bytes
        let other = try #require(wayIn("_sam")).bytes
        #expect(HouseholdCloudWayIn.isSameAccount(one, moved))
        #expect(HouseholdCloudWayIn.isSameAccount(one, bytes(2, ["_rae", "?"])))
        #expect(!HouseholdCloudWayIn.isSameAccount(one, other))
        #expect(!HouseholdCloudWayIn.isSameAccount(one, nil))
        #expect(!HouseholdCloudWayIn.isSameAccount(nil, nil))
        #expect(!HouseholdCloudWayIn.isSameAccount(Data(), Data()))
        #expect(!HouseholdCloudWayIn.isSameAccount(one, try #require(wayIn("_RAE")).bytes))
    }
}
