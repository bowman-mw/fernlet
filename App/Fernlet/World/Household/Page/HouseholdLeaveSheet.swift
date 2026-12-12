// HouseholdLeaveSheet.swift
// Fernlet
//
// Leave household (household spec section 15, `leave`): where it happens (this device and the person's other one),
// that nobody is told, what stays with the household and what goes with the person, then Stay and Leave.
//
// Drawn here, built later: the row "Your Just you list, Copy it as text before you go" comes with step 3c,
// which brings the Just you list.

import FernletDomainModel
import FernletUI
import SwiftUI

/// The Leave sheet.
struct HouseholdLeaveSheet: View {
    /// The household as the screens read it.
    let model: HouseholdScreenModel
    /// Leave: the person leaves on every one of their devices.
    let leave: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: FernletFrameRule.sectionSpacing) {
                    if model.othersRecipesAreNotHere {
                        HouseholdNoticeCard(sprite: WorldSprites.diary, title: Text(HouseholdPageCopy.leaveRecipesOff(model.thisWord)), warn: true)
                            .accessibilityIdentifier("household.leave.recipesOff")
                    }
                    HouseholdBody(text: Text(verbatim: introLine))
                    FernletFramedSection(header: Text(HouseholdPageCopy.staysWithHousehold)) {
                        thing(WorldSprites.diary, HouseholdPageCopy.recipesPutIn(model.counts.recipesPutIn),
                              detail: HouseholdPageCopy.stillTagged)
                        thing(WorldSprites.doc, HouseholdPageCopy.productsPutIn(model.counts.productsPutIn), detail: nil)
                        thing(YourSpacesSprites.house, HouseholdPageCopy.housePlantsPets, detail: nil)
                    }
                    if !model.othersRecipesAreNotHere {
                        FernletFramedSection(header: Text(HouseholdPageCopy.goesWithYou)) {
                            thing(WorldSprites.diary, HouseholdPageCopy.copyOfEvery(model.counts.recipesHere), detail: HouseholdPageCopy.tagsStay)
                            // "Your Just you list · Copy it as text before you go" comes with step 3c.
                        }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
            }
            FernletSheetFooter {
                EqualColumnsOrStackLayout(spacing: 10) {
                    Button { dismiss() } label: { Text(HouseholdPageCopy.stay).frame(maxWidth: .infinity) }
                        .buttonStyle(ActionPillButtonStyle(.secondary))
                        .keyboardShortcut(.cancelAction)
                        .accessibilityIdentifier("household.leave.stay")
                    Button {
                        leave()
                        dismiss()
                    } label: { Text(HouseholdPageCopy.leave).frame(maxWidth: .infinity) }
                        .buttonStyle(ActionPillButtonStyle(.destructive))
                        .accessibilityIdentifier("household.leave.go")
                }
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            SheetHeader(title: Text(HouseholdPageCopy.leaveTitle(model.householdWord)), onCancel: { dismiss() })
        }
        .fernletSheet()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("household.leaveSheet")
    }

    /// "On this iPhone and your iPad. Nobody is told. …": the devices only while another one is in.
    private var introLine: String {
        let devices = model.otherDevice.map { _ in AddressedCopy.plain(HouseholdPageCopy.leaveDevices(model.thisWord, other: model.otherWord)) }
        return ([devices].compactMap { $0 } + [AddressedCopy.plain(HouseholdPageCopy.leaveLine)]).joined(separator: " ")
    }

    /// One thing that stays or goes: one stop for VoiceOver.
    private func thing(_ sprite: WorldSprite, _ title: LocalizedStringResource, detail: LocalizedStringResource?) -> some View {
        HouseholdStillRow(label: HouseholdRowLabel(icon: .sprite(sprite), title: Text(title), detail: detail.map { Text($0) }))
    }
}
