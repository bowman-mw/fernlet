import FernletDomainModel
import Foundation
import WorldMapStore

/// The blue button's words while riding along in a car (owner, 2026-11-30), in the person's language: the drive card's
/// headings, End ride, and "Train, bus or boat?" with its three choices.
nonisolated enum WorldDriveCopy {
    /// The card's heading: "On the road", "On a train" once the person said so, "What are you on?" over the three.
    static func heading(_ heading: WorldQuickStartCard.Heading) -> String {
        switch heading {
        case .driving(let label?):
            AddressedCopy.plain(onA(label))
        case .rideKind:
            String(localized: "worldQuickStart.drive.rideKind.heading", defaultValue: "What are you on?",
                   comment: "World Home quick-start card heading over the three choices Train, Bus and Boat, while riding along (Spanish: ¿En qué vas?)")
        default:
            String(localized: "worldQuickStart.drive.heading", defaultValue: "On the road",
                   comment: "World Home quick-start card heading while the person rides along in a car (Spanish: En la carretera)")
        }
    }

    /// "On a train", "On a bus", "On a boat": the plate's title and the card's heading once the person said so.
    static func onA(_ label: WornRideLabel) -> LocalizedStringResource {
        switch label {
        case .train:
            LocalizedStringResource("worldQuickStart.drive.onATrain", defaultValue: "On a train",
                                    comment: "World Home: the riding-along plate's title and the quick-start heading once the person said this drive is a train (Spanish: En tren)")
        case .bus:
            LocalizedStringResource("worldQuickStart.drive.onABus", defaultValue: "On a bus",
                                    comment: "World Home: the riding-along plate's title and the quick-start heading once the person said this drive is a bus (Spanish: En autobús)")
        case .boat:
            LocalizedStringResource("worldQuickStart.drive.onABoat", defaultValue: "On a boat",
                                    comment: "World Home: the riding-along plate's title and the quick-start heading once the person said this drive is a boat or ferry (Spanish: En barco)")
        }
    }

    /// A drive card choice's name; ``WorldQuickStartCopy/title(_:)`` sends only these here, so any other is empty.
    static func title(_ option: WorldQuickStartOption) -> String {
        switch option {
        case .endRide:
            String(localized: "worldQuickStart.drive.endRide", defaultValue: "End ride",
                   comment: "World Home quick start while riding along in a car: ends the drive now (Spanish: Terminar el viaje)")
        case .rideKind(let label?):
            AddressedCopy.plain(onA(label))
        case .rideKind(nil):
            String(localized: "worldQuickStart.drive.rideKind", defaultValue: "Train, bus or boat?",
                   comment: "World Home quick start while riding along: opens the choices Train, Bus and Boat, for a drive that isn't a car (Spanish: ¿Tren, autobús o barco?)")
        case .rideIs(let label, _):
            kindName(label)
        default: ""
        }
    }

    /// A drive card choice's line; ``WorldQuickStartCopy/detail(_:)`` sends only these here, so any other is empty.
    static func detail(_ option: WorldQuickStartOption) -> String {
        switch option {
        case .endRide:
            String(localized: "worldQuickStart.drive.endRide.detail", defaultValue: "Ends this drive on the map now",
                   comment: "World Home quick start: under 'End ride'; the drive stops being mapped as a drive (Spanish: Termina ahora este trayecto en el mapa)")
        case .rideKind(nil):
            String(localized: "worldQuickStart.drive.rideKind.detail", defaultValue: "Not driving? Say what you're on",
                   comment: "World Home quick start: under 'Train, bus or boat?' (Spanish: ¿No vas en coche? Di en qué vas)")
        case .rideKind:
            String(localized: "worldQuickStart.drive.rideKind.change", defaultValue: "Tap to change",
                   comment: "World Home quick start: under 'On a train' (or bus, boat) once the person said what the drive is (Spanish: Toca para cambiarlo)")
        case .rideIs(_, chosen: true):
            String(localized: "worldQuickStart.drive.rideIs.chosen", defaultValue: "Chosen · tap again for a car",
                   comment: "World Home quick start: under the train, bus or boat the person already chose; tapping it again makes the drive a car (Spanish: Elegido · toca otra vez para coche)")
        case .rideIs(let label, _):
            kindEffect(label)
        default: ""
        }
    }

    /// "Train", "Bus", "Boat".
    private static func kindName(_ label: WornRideLabel) -> String {
        switch label {
        case .train:
            String(localized: "worldQuickStart.drive.train", defaultValue: "Train",
                   comment: "World Home quick start while riding along: this drive is a train (Spanish: Tren)")
        case .bus:
            String(localized: "worldQuickStart.drive.bus", defaultValue: "Bus",
                   comment: "World Home quick start while riding along: this drive is a bus (Spanish: Autobús)")
        case .boat:
            String(localized: "worldQuickStart.drive.boat", defaultValue: "Boat",
                   comment: "World Home quick start while riding along: this drive is a boat or ferry (Spanish: Barco)")
        }
    }

    /// What choosing it does to the map.
    private static func kindEffect(_ label: WornRideLabel) -> String {
        switch label {
        case .train:
            String(localized: "worldQuickStart.drive.train.detail", defaultValue: "Drawn as a rail line",
                   comment: "World Home quick start: under 'Train'; the ride shows as a rail line on the map (Spanish: Se dibuja como vía de tren)")
        case .bus:
            String(localized: "worldQuickStart.drive.bus.detail", defaultValue: "Kept as a road, never as your car",
                   comment: "World Home quick start: under 'Bus'; the ride shows as a road, and Fernlet never learns the bus as the person's car (Spanish: Se guarda como carretera, nunca como tu coche)")
        case .boat:
            String(localized: "worldQuickStart.drive.boat.detail", defaultValue: "Drawn as a ferry line",
                   comment: "World Home quick start: under 'Boat'; the ride shows as a ferry line on the map (Spanish: Se dibuja como ruta de ferri)")
        }
    }
}
