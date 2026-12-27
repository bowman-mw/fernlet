@testable import FernletCoachPairing
import Foundation
import Testing

/// The code on the screen, the two numbers and the names.
struct CoachPairingCodeTests {
    private let code = PairingCode(for: OwnKey().publicHalf)
    private func failure(_ text: String) -> PairingCode.Unreadable? {
        do throws(PairingCode.Unreadable) { _ = try PairingCode(scanned: CodeText(text)); return nil } catch { return error }
    }

    @Test func aCodeIsReadAsItWasWritten() throws {
        for _ in 0..<50 {
            let code = PairingCode(for: OwnKey().publicHalf), read = try PairingCode(scanned: code.text)
            #expect(read.fingerprint == code.fingerprint && read.secret == code.secret)
            #expect(code.text.text.utf8.count == 107 && code.text.text.hasPrefix("fernlet-coach-pair:1:"))
        }
        #expect(PairingCode(for: OwnKey().publicHalf).secret != code.secret)
    }

    @Test func aCodeThatIsntWholeIsRefused() {
        let text = code.text.text
        for count in 0..<text.count { #expect(failure(String(text.prefix(count))) == .notACoachCode, "\(count)") }
        for more in ["A", "AAAA", "=", " ", "\n", "\0", ":", String(repeating: "A", count: 100_000)] {
            #expect(failure(text + more) == .notACoachCode)
            #expect(failure(more + text) == .notACoachCode)
        }
    }

    /// One code has one spelling. The last letter carries four bits that count for nothing, so sixteen letters would do without the check.
    @Test func aSecondSpellingIsRefused() {
        let text = code.text.text, last = text.last!
        let letters = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
        #expect(letters.filter { failure(text.dropLast() + String($0)) == nil }.map(\.self).contains(last))
        #expect(letters.count { failure(text.dropLast() + String($0)) == nil } == 4)
        #expect(failure(text.uppercased()) == .notACoachCode)
        #expect(failure(text.replacing("pair:1:", with: "pair:01:")) == .notACoachCode)
        #expect(failure(text.replacing("pair:1:", with: "pair:+1:")) == .notACoachCode)
        #expect(failure("fernlet-coach-pair:1:" + String(repeating: "+", count: 86)) == .notACoachCode)
        #expect(failure("fernlet-coach-pair:1:" + String(repeating: "é", count: 43)) == .notACoachCode)
    }

    @Test func otherCodesAreToldApart() {
        for text in ["", "fernlet://verify?k=abc", "https://fernlet.com/coach", "4821", "fernlet-coach-pair", "fernlet-coach-pair::"] { #expect(failure(text) == .notACoachCode) }
        #expect(failure("fernlet-coach-pair:2:anything") == .otherVersion)
        #expect(failure("fernlet-coach-pair:12:") == .otherVersion)
    }

    /// A friend's code or a torn one leaves the camera on.
    @Test func thePhoneGoesOnScanning() {
        let meeting = Meeting()
        meeting.go(to: .showing)
        #expect(meeting.phone(.scanned(CodeText("fernlet://verify?k=abc"))).isEmpty && meeting.phoneStage == .scanning(.notACoachCode))
        #expect(meeting.phone(.scanned(CodeText(String(meeting.codeText.text.dropLast())))).isEmpty && meeting.phoneStage == .scanning(.notACoachCode))
        meeting.phone(.scanned(meeting.codeText))
        meeting.deliver()
        #expect(meeting.phoneSafetyCode != nil)
    }

    @Test func theTwoNumbers() {
        #expect(ListNumber("0042")?.digits == "0042")
        for wrong in ["", "482", "48211", "48 1", "４８２１", "-821", "abcd"] { #expect(ListNumber(wrong) == nil) }
        for _ in 0..<200 { #expect(ListNumber(ListNumber.random().digits) != nil) }
        #expect(SafetyCode(from: Data([0, 0, 0, 0, 0, 0, 0, 7])).digits == "000007")
        #expect(SafetyCode(from: Data([0, 0, 0, 0, 0, 0x0F, 0x42, 0x40, 9])).digits == "000000")
    }

    @Test func namesThatCantBeShownAreRefused() {
        for wrong in ["", "  ", "Sam\n", "Sam\u{202E}", "\u{0}", "a\u{2028}b", String(repeating: "a", count: 201),
                      "\u{200B}", "\u{200D}\u{FEFF}", "\u{3164}", "\u{2800}", "\u{E000}", "\u{301}", "\u{FE0F}", "\u{A0}\u{3000}", "\u{AD}"] { #expect(ShownName(wrong) == nil, "\(wrong.unicodeScalars.map(\.value))") }
        for right in ["Sam", " Sam ", "Zoë", "李", "👩‍🏫", "नीता", "سارة", "J.", "7", String(repeating: "a", count: 200)] { #expect(ShownName(right)?.text == right) }
        #expect(ShownName("e\u{301}") != ShownName("\u{e9}"), "what is signed tells them apart")
        #expect(ConnectionMark(Data(count: 31)) == nil && ConnectionMark(Data(count: 33)) == nil && ConnectionMark(Data(count: 32)) != nil)
    }

    /// Two lists of parts never give the same bytes.
    @Test func partsDontRunTogether() {
        let one = PairingText(.phoneAsks, version: 1).adding(Data("ab".utf8), Data("c".utf8)), two = PairingText(.phoneAsks, version: 1).adding(Data("a".utf8), Data("bc".utf8))
        #expect(one.bytes != two.bytes && one.bytes != PairingText(.phoneAsks, version: 1).adding(Data("abc".utf8)).bytes)
    }

    /// Written down once more, so that a change to what is signed is noticed: an app with the old words can't pair with one with the new.
    @Test func theSignedWordsAreFrozen() {
        #expect(PairingUse.allCases.map(\.rawValue) == ["phone-asks", "phone-commits", "phone-proof", "phone-says-same", "phone-key-from-throwaway", "phone-key-from-itself",
                                                        "coach-accepts", "coach-signs", "coach-says-same", "coach-has-key",
                                                        "proof-key", "safety-code-key", "safety-code", "key-fingerprint", "come-back"])
        #expect(PairingText(.phoneAsks, version: 1).bytes == Data([0, 0, 0, 0, 0, 0, 0, 32]) + Data("fernlet-coach|pairing|phone-asks".utf8) + Data([0, 0, 0, 0, 0, 0, 0, 1]) + Data("1".utf8))
    }
}
