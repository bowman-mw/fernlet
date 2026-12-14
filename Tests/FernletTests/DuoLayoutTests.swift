import CoreGraphics
import FernletUI
import SwiftUI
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

    // MARK: The recipe book, the Album and the camera (2026-12-14)

    @Test func theOpenBookIsCentredOnTheFoldWithItsTabsOnScreen() {
        let area = CGSize(width: 951, height: 553)
        let frame = DuoBookFrame.make(size: area, foldX: 475.5, originX: 0)
        #expect(frame.spineX == 475.5)
        // Both pages the same width, taller than wide, and the index tabs still inside the screen.
        #expect(frame.page.width < frame.page.height)
        #expect(frame.spineX - frame.page.width > 0)
        #expect(frame.spineX + frame.page.width + DuoBookFrame.tabWidth <= area.width)
        // The keyboard's shorter page never gives a negative one.
        #expect(DuoBookFrame.make(size: CGSize(width: 951, height: 10), foldX: 475.5, originX: 0).page.width == 0)
    }

    @Test func theBooksArrowsFollowTheContentsOrder() {
        let recipes = ["A", "B", "C"].map {
            DuoBookNeighbours.Neighbour(target: RecipeBookOpenTarget(id: UUID(), isSaved: false), name: $0)
        }
        let first = DuoBookNeighbours.of(recipes[0].target.id, in: recipes)
        #expect(first.previous == nil && first.next?.name == "B" && first.leftPage == 2)
        let last = DuoBookNeighbours.of(recipes[2].target.id, in: recipes)
        #expect(last.previous?.name == "B" && last.next == nil && last.leftPage == 6)
        // One the search or the filter hides has no neighbours, so no arrow jumps out of sight.
        #expect(DuoBookNeighbours.of(UUID(), in: recipes) == DuoBookNeighbours())
    }

    @Test func turningAndTabsMoveTheBook() {
        let book = DuoBook()
        let target = RecipeBookOpenTarget(id: UUID(), isSaved: true)
        book.turn(to: target, forward: false)
        #expect(book.turnedTo == target && !book.turnsForward && book.turnCount == 1)
        book.choose(.planner)
        #expect(book.isToolOpen && book.tool == .planner)
        book.choose(.list)
        #expect(book.isToolOpen && book.tool == .list)
        book.choose(.recipes)
        #expect(book.wantsContents)
    }

    @Test func aPageThatChangesItsTitleKeepsItsBack() {
        let plate = FernletPlateNavigation(rootTitle: "Food")
        let book = UUID(), tool = UUID()
        plate.show(id: book, title: "Recipe book", pop: {})
        plate.show(id: tool, title: "Meal planner", pop: {})
        plate.hide(id: book)
        plate.rename(id: tool, title: "Shopping list")
        #expect(plate.top?.title == "Shopping list" && plate.topBackTitle == "Recipe book")
        // A page covered by another stays covered when its title changes.
        plate.rename(id: book, title: "Book")
        #expect(plate.top?.title == "Shopping list" && plate.topBackTitle == "Book")
    }

    @Test func aPhotoBesideTheGridLeavesItsCardInSight() {
        let page = CGSize(width: 453, height: 565)
        #expect(DuoLayout.photoHeight(in: page, besideList: false) == 453 * 1.25)
        #expect(DuoLayout.photoHeight(in: page, besideList: true) <= page.height - 100)
        // Never squashed to nothing on a short page.
        #expect(DuoLayout.photoHeight(in: CGSize(width: 453, height: 200), besideList: true) >= 453 * 0.75)
    }

    @Test func theSelfieScreenIsOffWheneverAnythingCoversTheCamera() {
        #expect(DuoSelfieRules.mayShow(isOpen: true, isInFront: true, isCovered: false, canShoot: true))
        #expect(!DuoSelfieRules.mayShow(isOpen: false, isInFront: true, isCovered: false, canShoot: true))
        #expect(!DuoSelfieRules.mayShow(isOpen: true, isInFront: false, isCovered: false, canShoot: true))
        #expect(!DuoSelfieRules.mayShow(isOpen: true, isInFront: true, isCovered: true, canShoot: true))
        #expect(!DuoSelfieRules.mayShow(isOpen: true, isInFront: true, isCovered: false, canShoot: false))
    }

    @Test func sharedPiecesHearNothingOnAnOrdinaryIPhone() {
        #expect(DuoLayout.phone.fold == .none)
        #expect(!DuoLayout.phone.fold.isFolding)
        let open = DuoLayout(screen: .inner(foldX: 475.5), size: CGSize(width: 951, height: 669))
        #expect(open.fold.foldX == 475.5 && open.fold.isFolding && !open.fold.isOuter)
        #expect(DuoLayout(screen: .outer, size: CGSize(width: 466, height: 678)).fold.isOuter)
    }

    @Test func theClosedCamerasViewfinderClearsItsControls() {
        let insets = EdgeInsets(top: 82, leading: 0, bottom: 34, trailing: 0)
        let size = CGSize(width: 466, height: 562)
        let window = DisposableCameraView.viewfinderRect(in: size, safeArea: insets, landscape: false, bottomReserve: 44, topReserve: 10)
        #expect(window.minY == 92)
        #expect(window.height >= 290)
        #expect(window.maxY <= insets.top + size.height - 200)
    }
}
