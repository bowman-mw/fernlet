import Foundation

/// The blue button's words while riding along in a car (owner, 2026-11-30), in the person's language: the drive card's
/// heading and End ride.
nonisolated enum WorldDriveCopy {
    /// The card's heading while riding along.
    static var onTheRoad: String {
        String(localized: "worldQuickStart.drive.heading", defaultValue: "On the road",
               comment: "World Home quick-start card heading while the person rides along in a car (Spanish: En la carretera)")
    }

    /// A drive card choice's name; ``WorldQuickStartCopy/title(_:)`` sends only these here, so any other is empty.
    static func title(_ option: WorldQuickStartOption) -> String {
        switch option {
        case .endRide:
            String(localized: "worldQuickStart.drive.endRide", defaultValue: "End ride",
                   comment: "World Home quick start while riding along in a car: ends the drive now (Spanish: Terminar el viaje)")
        default: ""
        }
    }

    /// A drive card choice's line; ``WorldQuickStartCopy/detail(_:)`` sends only these here, so any other is empty.
    static func detail(_ option: WorldQuickStartOption) -> String {
        switch option {
        case .endRide:
            String(localized: "worldQuickStart.drive.endRide.detail", defaultValue: "Ends this drive on the map now",
                   comment: "World Home quick start: under 'End ride'; the drive stops being mapped as a drive (Spanish: Termina ahora este trayecto en el mapa)")
        default: ""
        }
    }
}
