// HouseholdInContent.swift
// Fernlet
//
// The household page while this device is in one (household spec section 15, `page`, `news`, `noic`, `notes`,
// `acct`, `acct2`, `age1`, `age2`, `alone`, `bl2`): the house with everyone inside, the lines and the one notice
// at the top, Who lives here, The household, Shared on this device, When you're close, Your devices, Add someone and
// Leave.
//
// When you're close (step 3a) is drawn only where the model says what its switch is: never in a build that does not
// catch up in person (`HouseholdBuild.catchesUpInPerson`).

import FernletDomainModel
import FernletHousehold
import FernletLook
import FernletUI
import SwiftUI

/// Where a tap on the household page goes; the page decides how it opens.
nonisolated enum HouseholdPageTarget: Hashable {
    /// One person's page.
    case person(HouseholdMemberID)
    /// Your devices.
    case devices
    /// The household's name.
    case name
    /// Leave household.
    case leave
    /// Add someone.
    case addSomeone
}

/// The row "The house" in The household (step 4a), where there is a house here.
nonisolated enum HouseholdHousePageRow: Equatable, Sendable {
    /// It opens the house.
    case opens
    /// No place is a home on the map yet: it says so, with the companion's name, and opens Homes and hotels.
    case noHome(companion: String)
}

/// The household page's column while this device is in a household.
struct HouseholdInContent: View {
    /// The household as the screens read it.
    let model: HouseholdScreenModel
    /// Now, for "Last caught up".
    let now: Date
    /// Whether recipes, or products and foods, are shared on this device, so that Put in more has something to open.
    var offersPutInMore = false
    /// How many dishes are on the table (step 3b); `nil` where there is no table or nothing to open it for, and the row isn't there.
    var tableDishes: Int?
    /// The row "The house" (step 4a); `nil` where there is no house here, and the row isn't there.
    var house: HouseholdHousePageRow?
    /// The host's actions.
    let handlers: HouseholdPageHandlers
    /// Opens a person, Your devices, the name, Leave or Add someone.
    let open: (HouseholdPageTarget) -> Void

    var body: some View {
        HouseholdPageColumn {
            HouseholdHouseScene(people: model.people)
            HouseholdTopNotices(model: model, handlers: handlers, open: open)
            whoSection
            switch model.standing {
            // The person's own homes stay, whatever the household's standing.
            case .pausedByAge:
                HouseholdHomesRow(action: handlers.openHomes)
                leaveButton
            case .anotherAccount:
                HouseholdHomesRow(action: handlers.openHomes)
            default:
                householdSection
                HouseholdHomesRow(action: handlers.openHomes)
                if !model.isAlone {
                    partsSection
                    if let isOn = model.catchUpIsOn { closeSection(isOn: isOn) }
                    devicesSection
                } else if model.myDevices.count > 1, let isOn = model.catchUpIsOn {
                    // Alone, with two devices that talk to each other (step 3b): without the switch that couldn't be turned off.
                    closeSection(isOn: isOn)
                }
                endButtons
            }
        }
        .accessibilityIdentifier("household.page")
    }

    // MARK: - Who lives here

    private var whoSection: some View {
        FernletFramedSection(header: Text(HouseholdPageCopy.whoLivesHere), footer: blockedNote) {
            ForEach(model.people) { person in
                if person.isMe {
                    HouseholdStillRow(label: HouseholdRowLabel(icon: .face(person.look, isMe: true), title: Text(HouseholdPageCopy.you)))
                } else {
                    HouseholdButtonRow(label: HouseholdRowLabel(icon: .face(person.look),
                                                                title: Text(verbatim: HouseholdPageFormat.name(person)),
                                                                detail: HouseholdPageFormat.detail(person, now: now).map { Text($0) })) {
                        open(.person(person.member))
                    }
                    .accessibilityIdentifier("household.person.\(person.id)")
                }
            }
        }
    }

    /// "Unblock Sam in Friends & Blocks." under the list, for each person blocked (`bl2`).
    private var blockedNote: Text? {
        let lines = model.others.filter(\.isBlocked).map { AddressedCopy.plain(HouseholdPageCopy.unblockIn(HouseholdPageFormat.name($0))) }
        return lines.isEmpty ? nil : Text(verbatim: lines.joined(separator: " "))
    }

    // MARK: - The household

    private var householdSection: some View {
        FernletFramedSection(header: Text(HouseholdPageCopy.theHousehold)) {
            HouseholdButtonRow(label: HouseholdRowLabel(icon: .sprite(YourSpacesSprites.house), title: Text(HouseholdPageCopy.name),
                                                        value: model.title.label)) { open(.name) }
                .accessibilityIdentifier("household.name")
            if let house { houseRow(house) }
            HouseholdButtonRow(label: HouseholdRowLabel(icon: .sprite(WorldSprites.bowlInk),
                                                        title: Text(model.sharing == .mostMeals ? HouseholdPageCopy.sharesMostMeals
                                                                                                : HouseholdPageCopy.sharesBasics)),
                               action: handlers.openSharing)
                .accessibilityIdentifier("household.sharing")
            if let tableDishes {
                HouseholdButtonRow(label: HouseholdRowLabel(icon: .sprite(HouseholdJoinSprites.pot), title: Text(HouseholdTableCopy.title),
                                                            value: tableDishes > 0 ? Text(HouseholdTableCopy.dishes(tableDishes)) : nil),
                                   action: handlers.openTable)
                    .accessibilityIdentifier("household.table")
            }
            if offersPutInMore {
                HouseholdButtonRow(label: HouseholdRowLabel(icon: .sprite(WorldSprites.plus), title: Text(HouseholdRecipeCopy.putInMore)),
                                   action: handlers.putInMore)
                    .accessibilityIdentifier("household.putInMore")
            }
        }
    }

    /// "The house": the house, or with no home on the map yet a line about that, opening Homes and hotels.
    private func houseRow(_ row: HouseholdHousePageRow) -> some View {
        var detail: Text?
        if case .noHome(let companion) = row { detail = Text(HouseholdHouseCopy.noHome(companion)) }
        return HouseholdButtonRow(label: HouseholdRowLabel(icon: .sprite(YourSpacesSprites.house), title: Text(HouseholdHouseCopy.theHouse),
                                                           detail: detail),
                                  action: row == .opens ? handlers.openHouse : handlers.openHomes)
            .accessibilityIdentifier("household.house")
    }

    // MARK: - Shared on this device

    private var partsSection: some View {
        FernletFramedSection(header: Text(HouseholdPageCopy.sharedHere), footer: Text(HouseholdPageCopy.partsNote)) {
            ForEach(model.parts) { part in
                Toggle(isOn: Binding(get: { part.isOn }, set: { handlers.setPart(part.part, $0) })) {
                    HouseholdRowLabel(icon: .sprite(HouseholdPageSprites.part(part.part)), title: Text(Self.partName(part.part)))
                }
                .accessibilityIdentifier("household.part.\(part.part.rawValue)")
            }
        }
    }

    /// One part's switch, by name.
    static func partName(_ part: HouseholdPart) -> LocalizedStringResource {
        switch part {
        case .recipes: HouseholdPageCopy.partRecipes
        case .products: HouseholdPageCopy.partProducts
        case .groceries: HouseholdPageCopy.partGroceries
        case .homeGym: HouseholdPageCopy.partHomeGym
        case .house: HouseholdPageCopy.partHouse
        }
    }

    // MARK: - When you're close

    /// The one switch for catching up in person, on this device only. VoiceOver reads its two lines as its name and says
    /// whether it is on, as for the switches above it.
    private func closeSection(isOn: Bool) -> some View {
        FernletFramedSection(header: Text(HouseholdPageCopy.whenClose)) {
            Toggle(isOn: Binding(get: { isOn }, set: { handlers.setCatchUp($0) })) {
                HouseholdRowLabel(icon: .sprite(WorldSprites.waves), title: Text(HouseholdPageCopy.catchUpInPerson),
                                  detail: Text(HouseholdPageCopy.catchUpInPersonDetail))
            }
            .accessibilityIdentifier("household.catchUp")
        }
    }

    // MARK: - Your devices

    private var devicesSection: some View {
        FernletFramedSection(header: Text(HouseholdPageCopy.yourDevices)) {
            ForEach(model.myDevices) { device in
                if device.isThisDevice {
                    HouseholdStillRow(label: HouseholdRowLabel(icon: .sprite(HouseholdPageSprites.device(device.kind)),
                                                               title: Text(HouseholdPageCopy.thisDevice(model.thisWord))))
                } else {
                    HouseholdButtonRow(label: HouseholdRowLabel(
                        icon: .sprite(HouseholdPageSprites.device(device.kind)),
                        title: Text(verbatim: HouseholdPageFormat.deviceName(device, among: model.myDevices)),
                        detail: device.hasOpened == false ? Text(HouseholdPageCopy.notOpenedYet) : nil)) { open(.devices) }
                }
            }
            HouseholdButtonRow(label: HouseholdRowLabel(icon: .sprite(WorldSprites.plus), title: Text(HouseholdPageCopy.addAnotherDevice)),
                               action: handlers.addDevice)
                .accessibilityIdentifier("household.addDevice")
        }
    }

    // MARK: - The end

    private var endButtons: some View {
        VStack(spacing: 10) {
            HouseholdPageButton(title: Text(HouseholdPageCopy.addSomeone), sprite: WorldSprites.plus) { open(.addSomeone) }
                .accessibilityIdentifier("household.addSomeone")
            leaveButton
        }
    }

    private var leaveButton: some View {
        HouseholdPageButton(title: Text(HouseholdPageCopy.leaveHousehold), kind: .destructive) { open(.leave) }
            .accessibilityIdentifier("household.leave")
    }
}
