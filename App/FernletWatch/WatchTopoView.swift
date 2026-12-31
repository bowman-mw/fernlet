import SwiftUI

/// What the topographic map is to show now.
struct WatchTopoNeed: Hashable {
    /// Which cut (``WatchTopoCut/mark``); nil for none.
    let cut: Data?
    let here: GeoPoint
    let camera: WatchMapCamera
    let look: WatchTopoScene.Look
    let room: WatchTopoRoom
    let grow: Double
    let scale: Double
}

/// The topographic map's pictures: the ground, one a zoom step, and the names on the one in sight.
///
/// Pictures are drawn off the main actor, one at a time, the newest need first: turning the Crown through all three steps
/// draws at most the one begun and the one it stops at. While there is no cut there is nothing here, and the map is the one
/// without it.
@Observable
final class WatchTopoBook {
    /// Whether the topographic map stands in for the streets and the forest: there is a picture, and the person is on it.
    private(set) var isShown = false
    private(set) var pictures: [WatchMapZoom: WatchTopoPicture] = [:]
    private(set) var lettering: WatchTopoLettering?
    @ObservationIgnored private var cut: WatchTopoCut?
    @ObservationIgnored private var need: WatchTopoNeed?
    @ObservationIgnored private var isDrawing = false

    /// The most pictures drawn in one go, before the next change asks again.
    private static let mostInOneGo = 20

    /// Something to draw.
    private nonisolated enum Job: Sendable {
        case ground(WatchTopoCut, WatchTopoPicture.Subject, WatchForestFrame)
        case names(WatchTopoPicture, WatchTopoLettering.Subject, corner: CGPoint)
    }

    /// Something drawn.
    private nonisolated enum Made: Sendable {
        case ground(WatchTopoPicture)
        case names(WatchTopoLettering)
    }

    /// The credit for what is on the map: nil while the topographic map isn't.
    var credit: String? {
        guard isShown, let sources = pictures.values.first?.sources else { return nil }
        return WatchTopoRules.credit(for: sources)
    }

    /// The picture for `zoom`, or while it is drawn the one of another step, to be shown larger or smaller.
    func picture(for zoom: WatchMapZoom) -> WatchTopoPicture? {
        pictures[zoom] ?? pictures.values.min { abs($0.subject.look.zoom.rawValue - zoom.rawValue) < abs($1.subject.look.zoom.rawValue - zoom.rawValue) }
    }

    /// Draws what `need` lacks of `cut`. A call while another one draws only leaves its need, which that one sees next.
    func follow(_ need: WatchTopoNeed, of cut: WatchTopoCut?) async {
        (self.need, self.cut) = (need, cut)
        settle()
        guard !isDrawing else { return }
        isDrawing = true
        defer { isDrawing = false }
        for _ in 0..<Self.mostInOneGo {
            guard let job = nextJob(), let made = await Self.draw(job) else { return }
            take(made)
        }
    }

    /// Lets go of what the cut held now didn't make, and shows the map or takes it away.
    private func settle() {
        guard let need, cut != nil else {
            if isShown { isShown = false }
            if !pictures.isEmpty { pictures = [:] }
            if lettering != nil { lettering = nil }
            return
        }
        let shows = !pictures.isEmpty && WatchTopoRules.shows(cut, at: need.here, wasShown: isShown)
        if isShown != shows { isShown = shows }
    }

    /// The first thing missing for the newest need: the ground, then the names on it.
    private func nextJob() -> Job? {
        guard let need, let cut, WatchTopoRules.shows(cut, at: need.here, wasShown: isShown) else { return nil }
        let subject = WatchTopoPicture.Subject(cut: cut.mark, look: need.look, scale: need.scale)
        guard let picture = pictures[need.look.zoom], picture.fits(subject, need.camera) else {
            return .ground(cut, subject, WatchForestFrame(round: need.camera))
        }
        let names = WatchTopoLettering.Subject(picture: subject, frame: picture.frame, room: need.room, grow: need.grow)
        let corner = Self.corner(of: need.camera, on: picture.frame)
        return lettering?.fits(names, corner) == true ? nil : .names(picture, names, corner: corner)
    }

    /// Where the top left corner of `camera`'s screen lies on a picture over `frame`, in points.
    private static func corner(of camera: WatchMapCamera, on frame: WatchForestFrame) -> CGPoint {
        let corner = frame.corner(on: camera)
        return CGPoint(x: -corner.x, y: -corner.y)
    }

    private func take(_ made: Made) {
        switch made {
        case .ground(let picture):
            // The cut went, or another came, while it was drawn.
            guard picture.subject.cut == cut?.mark else { return }
            // Pictures of an older cut, or in another unit, stay until the first new one is here.
            let isSame = { (other: WatchTopoPicture) in
                other.subject.cut == picture.subject.cut && other.subject.look.imperial == picture.subject.look.imperial
                    && other.subject.look.locale == picture.subject.look.locale
            }
            pictures = pictures.filter { isSame($0.value) }
            pictures[picture.subject.look.zoom] = picture
        case .names(let lettering):
            guard lettering.subject.picture.cut == cut?.mark else { return }
            self.lettering = lettering
        }
        settle()
    }

    @concurrent private nonisolated static func draw(_ job: Job) async -> Made? {
        switch job {
        case .ground(let cut, let subject, let frame): WatchTopoPainter.picture(of: cut, subject, over: frame).map(Made.ground)
        case .names(let picture, let subject, let corner): WatchTopoPainter.lettering(on: picture, subject, corner: corner).map(Made.names)
        }
    }
}

/// The ground of the topographic map, moved to where it lies under the camera.
struct WatchTopoGroundView: View {
    let book: WatchTopoBook
    let camera: WatchMapCamera
    let zoom: WatchMapZoom

    var body: some View {
        WatchMapLook.plain
            .overlay(alignment: .topLeading) {
                if let picture = book.picture(for: zoom) { WatchTopoSheet(image: picture.image, frame: picture.frame, camera: camera) }
            }
            .clipped()
            .allowsHitTesting(false)
    }
}

/// The names of the topographic map, over the person's line.
struct WatchTopoLetteringView: View {
    let book: WatchTopoBook
    let camera: WatchMapCamera

    var body: some View {
        Color.clear
            .overlay(alignment: .topLeading) {
                // Names of another step would be the wrong size, so they wait for their own.
                if let lettering = book.lettering, lettering.subject.frame.perUnit == camera.perUnit {
                    WatchTopoSheet(image: lettering.image, frame: lettering.subject.frame, camera: camera)
                }
            }
            .clipped()
            .allowsHitTesting(false)
    }
}

/// A picture over `frame` where the camera sees it, on whole pixels.
struct WatchTopoSheet: View {
    let image: CGImage
    let frame: WatchForestFrame
    let camera: WatchMapCamera
    @Environment(\.displayScale) private var scale

    var body: some View {
        let corner = frame.corner(on: camera), size = camera.perUnit / frame.perUnit
        Image(decorative: image, scale: scale)
            .resizable()
            .frame(width: frame.width * size, height: frame.height * size)
            .offset(x: (corner.x * scale).rounded() / scale, y: (corner.y * scale).rounded() / scale)
    }
}
