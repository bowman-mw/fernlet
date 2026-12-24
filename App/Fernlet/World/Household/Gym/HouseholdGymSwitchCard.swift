// HouseholdGymSwitchCard.swift
// Fernlet
//
// The top of the equipment page in a household (step 3d; `h1`, `h6` to `h8`, `h15` to `h17`): the switch "This place is the
// household's" and, while it is on, the one notice under it.

import FernletHousehold
import FernletLook
import FernletUI
import SwiftUI

/// "This place is the household's": the house, whose list the place uses, and the switch.
struct HouseholdGymSwitchCard: View {
    let board: HouseholdGymBoard
    /// Whether the place has a list of its own to keep.
    let hasOwn: Bool
    /// Whether the place is the household's. Setting it asks first: nothing changes until the question is answered.
    @Binding var isOn: Bool

    var body: some View {
        FernletFramedSection {
            Toggle(isOn: $isOn) {
                HouseholdRowLabel(icon: .sprite(YourSpacesSprites.house), title: Text(HouseholdGymCopy.switchTitle),
                                  detail: Text(HouseholdGymWording.switchLine(isOn: isOn, hasOwn: hasOwn, household: board.household)))
            }
            // Off it goes always; on, with the household paused or not read yet, only where there is a list to use.
            .disabled(!isOn && !board.mayTurnOn)
            .accessibilityIdentifier("household.gym.switch")
        }
    }
}

/// The one notice under the switch, or the line that anyone can change the list.
struct HouseholdGymNoticeCard: View {
    let notice: HouseholdGymNotice
    let board: HouseholdGymBoard
    /// "iPhone", as a sentence names this device.
    let device: String
    /// Whether the person has changes of their own that aren't saved yet.
    let keepsMine: Bool
    let closeChanged: () -> Void
    let closeNews: () -> Void

    var body: some View {
        switch notice {
        case .everyone:
            HouseholdNote(text: Text(HouseholdGymCopy.forEveryone))
                .accessibilityIdentifier("household.gym.everyone")
        case .paused:
            card(WorldSprites.lock, HouseholdPageCopy.pausedTitle(board.household), HouseholdGymCopy.pausedLine, id: "paused")
        case .gettingReady:
            card(WorldSprites.clock, HouseholdPageCopy.gettingReadyTitle(board.household), HouseholdPageCopy.gettingReadyLine, id: "ready")
        case .household(let notice):
            householdCard(notice)
        case .changed(let change):
            HouseholdNoticeCard(sprite: FriendsSprites.info, title: Text(HouseholdGymCopy.changedTitle),
                                detail: Text(verbatim: HouseholdGymWording.changed(change, keepsMine: keepsMine)), onClose: closeChanged)
                .accessibilityIdentifier("household.gym.notice.changed")
        case .news(let things):
            if let lines = HouseholdGymWording.news(things, bar: board.list.bar) {
                HouseholdNoticeCard(sprite: OnboardingArt.bell, title: Text(verbatim: lines.title), detail: lines.detail.map { Text(verbatim: $0) },
                                    onClose: closeNews)
                    .accessibilityIdentifier("household.gym.notice.new")
            }
        case .empty:
            card(MealTypeSprite.dumbbell, HouseholdGymCopy.emptyTitle, HouseholdGymCopy.emptyLine, id: "empty")
        }
    }

    /// What the household says of iCloud and of updates, in the home gym's words where the page's speak of recipes.
    @ViewBuilder private func householdCard(_ notice: HouseholdNotice) -> some View {
        switch notice {
        case .noICloud:
            card(HouseholdPageSprites.cloudOff, HouseholdPageCopy.noICloudTitle(device), HouseholdGymCopy.noICloudLine, id: "noICloud")
        case .changesWaiting(let count):
            card(HouseholdPageSprites.cloudOff, HouseholdPageCopy.changesWaitingTitle(count),
                 count == 1 ? HouseholdGymCopy.oneWaits(device) : HouseholdPageCopy.changesWaitingLine(device), id: "waiting")
        case .iCloudFull:
            card(SettingsTileArt.cloud, HouseholdPageCopy.iCloudFullTitle, HouseholdPageCopy.iCloudFullLine(device), id: "full")
        case .noRoomToShare:
            card(SettingsTileArt.cloud, HouseholdPageCopy.noRoomTitle, HouseholdPageCopy.noRoomLine(device), id: "noRoom")
        case .updateFernlet:
            card(FriendsSprites.info, HouseholdPageCopy.updateTitle, HouseholdPageCopy.updateLine(device), id: "update")
        case .gettingReady:
            card(WorldSprites.clock, HouseholdPageCopy.gettingReadyTitle(board.household), HouseholdPageCopy.gettingReadyLine, id: "ready")
        case .syncOff:
            // The person's own sync has nothing to do with the household's list.
            EmptyView()
        }
    }

    private func card(_ sprite: WorldSprite, _ title: LocalizedStringResource, _ line: LocalizedStringResource, id: String) -> some View {
        HouseholdNoticeCard(sprite: sprite, title: Text(title), detail: Text(line))
            .accessibilityIdentifier("household.gym.notice.\(id)")
    }
}
