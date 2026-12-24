// HouseholdTopNotices.swift
// Fernlet
//
// What sits at the top of the household page, under the house (household spec section 15): the lines closed
// with × ("Rae added a new device for Sam", "Maple Street now shares the basics"), the date-and-time line while
// it is true, then one notice at a time (`noic`, `notes`), the pause notices (`acct`, `acct2`, `age1`, `age2`)
// and "You're the only one here" (`alone`). No notification and no badge says any of it anywhere else.

import FernletDomainModel
import FernletLook
import FernletUI
import SwiftUI

/// The lines and the notice at the top of the household page.
struct HouseholdTopNotices: View {
    let model: HouseholdScreenModel
    let handlers: HouseholdPageHandlers
    /// Opens Leave (the account pause) or Add another device's flow.
    let open: (HouseholdPageTarget) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(model.lines) { line in lineCard(line) }
            if model.showsDateLine {
                HouseholdNoticeCard(sprite: WorldSprites.clock, title: Text(HouseholdPageCopy.dateTitle),
                                    detail: Text(HouseholdPageCopy.dateLine), warn: true)
                    .accessibilityIdentifier("household.line.date")
            }
            standingNotice
            if let notice = model.notice { noticeCard(notice) }
            if model.isAlone, model.standing == .active { aloneCard }
        }
    }

    // MARK: - Lines

    @ViewBuilder
    private func lineCard(_ line: HouseholdLine) -> some View {
        switch line {
        case .newDevice(let id, let adder, let owner):
            HouseholdNoticeCard(sprite: HouseholdPageSprites.phone,
                                title: Text(HouseholdPageCopy.newDevice(adder: adder ?? someone, owner: owner ?? someone)),
                                detail: Text(HouseholdPageCopy.newDeviceAsk), onClose: { handlers.closeLine(id) })
                .accessibilityIdentifier("household.line.newDevice")
        case .sharesBasics(let id):
            HouseholdNoticeCard(sprite: WorldSprites.bowlInk, title: Text(HouseholdPageCopy.nowSharesBasics(model.householdWord)),
                                detail: Text(HouseholdPageCopy.nowSharesBasicsLine), onClose: { handlers.closeLine(id) })
                .accessibilityIdentifier("household.line.basics")
        }
    }

    /// "Someone", for a person whose name this device never showed.
    private var someone: String { AddressedCopy.plain(HouseholdPageCopy.someone) }

    // MARK: - The pauses

    @ViewBuilder
    private var standingNotice: some View {
        switch model.standing {
        case .anotherAccount(let hasAnotherOwnDevice):
            accountCard(withDevice: hasAnotherOwnDevice)
        case .pausedByAge(.communicationLimits):
            HouseholdNoticeCard(sprite: WorldSprites.lock, title: Text(HouseholdPageCopy.pausedTitle(model.householdWord)),
                                detail: Text(HouseholdPageCopy.limitsLine), warn: true)
        case .pausedByAge(.switchedOff):
            HouseholdNoticeCard(sprite: WorldSprites.lock, title: Text(HouseholdPageCopy.pausedTitle(model.householdWord)),
                                detail: Text(HouseholdPageCopy.switchedOffLine), warn: true)
        case .pausedByAge(.belowMinimumAge):
            HouseholdNoticeCard(sprite: WorldSprites.lock, title: Text(HouseholdPageCopy.underAgeTitle),
                                detail: Text(HouseholdPageCopy.underAgeLine), warn: true, buttons: {
                HouseholdSmallButton(title: Text(HouseholdPageCopy.checkAge), action: handlers.checkAge)
            })
        default:
            EmptyView()
        }
    }

    /// "Paused: a different iCloud account" (`acct`), or with another device in (`acct2`).
    @ViewBuilder
    private func accountCard(withDevice: Bool) -> some View {
        let title = Text(HouseholdPageCopy.otherAccountTitle)
        if withDevice {
            HouseholdNoticeCard(sprite: WorldSprites.lock, title: title,
                                detail: Text(HouseholdPageCopy.otherAccountLineWithDevice(model.thisWord, other: model.otherWord,
                                                                                          household: model.householdWord)),
                                warn: true, buttons: {
                HouseholdSmallButton(title: Text(HouseholdPageCopy.forgetHere), kind: .destructive, action: handlers.forgetHere)
            })
        } else {
            HouseholdNoticeCard(sprite: WorldSprites.lock, title: title,
                                detail: Text(HouseholdPageCopy.otherAccountLine(model.thisWord, household: model.householdWord)),
                                warn: true, buttons: {
                HouseholdSmallButton(title: Text(HouseholdPageCopy.leaveHousehold), kind: .destructive) { open(.leave) }
            })
        }
    }

    // MARK: - The notice

    @ViewBuilder
    private func noticeCard(_ notice: HouseholdNotice) -> some View {
        let device = model.thisWord
        switch notice {
        case .noICloud:
            HouseholdNoticeCard(sprite: HouseholdPageSprites.cloudOff, title: Text(HouseholdPageCopy.noICloudTitle(device)),
                                detail: Text(HouseholdPageCopy.noICloudLine), warn: true)
        case .iCloudFull:
            HouseholdNoticeCard(sprite: SettingsTileArt.cloud, title: Text(HouseholdPageCopy.iCloudFullTitle),
                                detail: Text(HouseholdPageCopy.iCloudFullLine(device)), warn: true)
        case .noRoomToShare:
            HouseholdNoticeCard(sprite: SettingsTileArt.cloud, title: Text(HouseholdPageCopy.noRoomTitle),
                                detail: Text(HouseholdPageCopy.noRoomLine(device)), warn: true)
        case .gettingReady:
            HouseholdNoticeCard(sprite: WorldSprites.clock, title: Text(HouseholdPageCopy.gettingReadyTitle(model.householdWord)),
                                detail: Text(HouseholdPageCopy.gettingReadyLine))
        case .changesWaiting(let count):
            HouseholdNoticeCard(sprite: HouseholdPageSprites.cloudOff, title: Text(HouseholdPageCopy.changesWaitingTitle(count)),
                                detail: Text(HouseholdPageCopy.changesWaitingLine(device)))
        case .updateFernlet:
            HouseholdNoticeCard(sprite: FriendsSprites.info, title: Text(HouseholdPageCopy.updateTitle),
                                detail: Text(HouseholdPageCopy.updateLine(device)))
        case .syncOff:
            HouseholdNoticeCard(sprite: SettingsTileArt.cloud, title: Text(HouseholdPageCopy.syncOffTitle(device)),
                                detail: Text(HouseholdPageCopy.syncOffLine(device)),
                                onClose: { handlers.closeLine(HouseholdLineMarks.syncOffID) })
        }
    }

    // MARK: - Alone

    /// "You're the only one here", with Copy the others' recipes and Add another device, stacked (`alone`).
    private var aloneCard: some View {
        HouseholdNoticeCard(sprite: YourSpacesSprites.house, title: Text(HouseholdPageCopy.aloneTitle),
                            detail: Text(HouseholdPageCopy.aloneLine), buttons: {
            HouseholdNoticeButtons(stacks: true) {
                if model.counts.othersRecipes > 0 {
                    HouseholdSmallButton(title: Text(HouseholdPageCopy.copyRecipes(model.counts.othersRecipes)), kind: .primary,
                                         action: handlers.copyOthersRecipes)
                }
                HouseholdSmallButton(title: Text(HouseholdPageCopy.addAnotherDevice), action: handlers.addDevice)
            }
        })
        .accessibilityIdentifier("household.alone")
    }
}
