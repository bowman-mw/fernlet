// HouseholdNoneContent.swift
// Fernlet
//
// Settings › Household with no household on this device (household spec section 15, `nohh`, `nouwb`): your
// companion in front of the house, "No household yet", how to start or join one, and the way in for a second
// device. A device that can't meet someone new (no ultra-wideband) is told so here, and only here.

import FernletDomainModel
import FernletUI
import SwiftUI

/// The household page's column with no household: `nohh`, or `nouwb` on a device that can't meet people.
struct HouseholdNoneContent: View {
    /// This device: its kind and whether it can meet someone new.
    let model: HouseholdScreenModel
    /// This person's companion look, for the picture.
    let companion: CompanionAppearance
    /// "I'm in one on another device": add this device with codes.
    let addThisDevice: () -> Void

    var body: some View {
        HouseholdPageColumn {
            HouseholdFrontScene(look: companion)
            HouseholdHeading(text: Text(HouseholdPageCopy.noneTitle))
            if model.canMeetPeople {
                HouseholdBody(text: Text(HouseholdPageCopy.noneLine))
                FernletFramedSection(header: nil) {
                    HouseholdStillRow(label: HouseholdRowLabel(icon: .sprite(FriendsSprites.people),
                                                               title: Text(HouseholdPageCopy.startOrJoin),
                                                               detail: Text(HouseholdPageCopy.startOrJoinDetail)))
                    otherDeviceRow
                }
            } else {
                HouseholdNoticeCard(sprite: WorldSprites.waves, title: Text(HouseholdPageCopy.cantMeetTitle(model.thisWord)),
                                    detail: Text(HouseholdPageCopy.cantMeetLine(model.thisWord)), warn: true)
                FernletFramedSection(header: nil, footer: Text(HouseholdPageCopy.secondDevice)) {
                    otherDeviceRow
                }
            }
        }
        .accessibilityIdentifier("household.none")
    }

    /// "I'm in one on another device · Add this device with codes".
    private var otherDeviceRow: some View {
        HouseholdButtonRow(label: HouseholdRowLabel(icon: .sprite(HouseholdPageSprites.pad),
                                                    title: Text(HouseholdPageCopy.otherDevice),
                                                    detail: Text(HouseholdPageCopy.otherDeviceDetail)),
                           action: addThisDevice)
            .accessibilityIdentifier("household.none.otherDevice")
    }
}
