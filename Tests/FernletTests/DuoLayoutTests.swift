import CoreGraphics
import Testing
@testable import Fernlet

/// The iPhone Duo's layout rules (N16), at the sizes measured on the iPhone Duo simulator.
@MainActor
struct DuoLayoutTests {
    private static let innerSize = CGSize(width: 951, height: 669)
    private static let outerSize = CGSize(width: 466, height: 678)
    private static let fold = CGRect(x: 455.5, y: 0, width: 40, height: 669)

    @Test("Every ordinary iPhone keeps the iPhone layout, upright and on its side")
    func ordinaryIPhones() {
        let sizes = [CGSize(width: 375, height: 667), CGSize(width: 402, height: 874), CGSize(width: 420, height: 912),
                     CGSize(width: 440, height: 956), CGSize(width: 874, height: 402)]
        for size in sizes {
            #expect(DuoLayout.make(size: size, fold: nil, hasHinge: false) == .phone)
        }
        #expect(DuoLayout.phone.barBottomGap == WorldItemBar.bottomGap)
        #expect(DuoLayout.phone.cornerLift == WorldMapHome.bottomLift)
        #expect(DuoLayout.phone.creditInset == WorldMapHome.creditInset)
    }

    @Test("Closed is the outer screen; open is the inner one, its fold in the middle")
    func duoScreens() {
        #expect(DuoLayout.make(size: Self.outerSize, fold: nil, hasHinge: true).isOuter)
        #expect(DuoLayout.make(size: Self.innerSize, fold: Self.fold, hasHinge: true).foldX == 475.5)
    }

    @Test("A fold that lies across, or a window with no fold in it, keeps the iPhone layout")
    func undrawnShapes() {
        let upright = DuoLayout.make(size: CGSize(width: 669, height: 951),
                                     fold: CGRect(x: 0, y: 455.5, width: 669, height: 40), hasHinge: true)
        #expect(upright.isPhone)
        #expect(DuoLayout.make(size: CGSize(width: 470, height: 669 * 1.2), fold: nil, hasHinge: true).isPhone)
        #expect(DuoLayout.make(size: CGSize(width: 455, height: 669), fold: CGRect(x: 440, y: 0, width: 15, height: 669),
                               hasHinge: true).isPhone)
    }

    @Test("No part of the open bar comes within 20 pt of the fold, whichever side is picked", arguments: DuoBarPlacement.allCases)
    func barKeepsClearOfTheFold(placement: DuoBarPlacement) {
        let layout = DuoLayout.make(size: Self.innerSize, fold: Self.fold, hasHinge: true)
        let spans = layout.openBarSpans(placement)
        #expect(spans.count == (placement == .split ? 2 : 1))
        for span in spans {
            #expect(span.upperBound <= layout.leadingHalf.upperBound || span.lowerBound >= layout.trailingHalf.lowerBound)
            #expect(span.lowerBound >= 0 && span.upperBound <= Self.innerSize.width)
        }
    }

    @Test("The outer rail starts under the clock and battery, and leaves every slot a full touch target")
    func railClearsTheStatusCorner() {
        #expect(DuoLayout.railTop > DuoLayout.statusCorner.height)
        let height = Self.outerSize.height - DuoLayout.railTop - DuoLayout.railBottomGap - 8
        #expect(height / 6.3 >= 62)
        #expect(DuoLayout.make(size: Self.outerSize, fold: nil, hasHinge: true).cornerTrailing
                > DuoLayout.railWidth + DuoLayout.railTrailingGap)
    }

    @Test("The stored words for the bar's place never change")
    func frozenTokens() {
        #expect(DuoBarPlacement.allCases.map(\.rawValue) == ["split", "left", "right"])
        #expect(DuoBarPlacement.storageKey == "fernlet.duo.itemBarPlacement")
    }
}
