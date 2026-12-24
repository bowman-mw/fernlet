// HouseholdLeaveSheet.swift
// Fernlet
//
// Leave household (household spec section 15, `leave`): where it happens (this device and the person's other one),
// that nobody is told, what stays with the household and what goes with the person, then Stay and Leave.
//
// Your Just you list (step 3c) goes when the person leaves, so it is offered as text first: a tap copies it.

import FernletDomainModel
import FernletLook
import FernletUI
import SwiftUI
import UniformTypeIdentifiers

/// The Leave sheet.
struct HouseholdLeaveSheet: View {
    /// The household as the screens read it.
    let model: HouseholdScreenModel
    /// Leave: the person leaves on every one of their devices.
    let leave: () -> Void
    /// The person's Just you list as text; `nil` while there is nothing on it, or groceries are off here.
    var justYouList: String?
    /// Whether a dish of the person's own is on the table (step 3b).
    var hasOwnDish = false
    @State private var hasCopied = false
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
                        thing(WorldSprites.basket, HouseholdGroceryCopy.listAndGym, detail: nil)
                        thing(YourSpacesSprites.house, HouseholdPageCopy.housePlantsPets, detail: nil)
                        if hasOwnDish { thing(HouseholdJoinSprites.pot, HouseholdTableCopy.yourDishes, detail: HouseholdTableCopy.yourDishesLine) }
                    }
                    if !model.othersRecipesAreNotHere || justYouList != nil {
                        FernletFramedSection(header: Text(HouseholdPageCopy.goesWithYou)) {
                            if !model.othersRecipesAreNotHere {
                                thing(WorldSprites.diary, HouseholdPageCopy.copyOfEvery(model.counts.recipesHere), detail: HouseholdPageCopy.tagsStay)
                            }
                            if let justYouList { copyRow(justYouList) }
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

    /// "Your Just you list": a tap copies it as text, for this device alone.
    private func copyRow(_ text: String) -> some View {
        HouseholdButtonRow(label: HouseholdRowLabel(icon: .sprite(hasCopied ? WorldSprites.check : WorldSprites.doc), title: Text(HouseholdGroceryCopy.yourJustYouList),
                                                    detail: Text(hasCopied ? HouseholdGroceryCopy.copied : HouseholdGroceryCopy.copyBeforeYouGo)),
                           opens: !hasCopied) {
            // The general pasteboard is shared with the person's other devices: this stays here.
            UIPasteboard.general.setItems([[UTType.utf8PlainText.identifier: text]], options: [.localOnly: true])
            hasCopied = true
            FernletFeedback.system.play(.done)
            FernletAnnouncer.system.announce(.success, HouseholdGroceryCopy.copied)
        }
        .accessibilityIdentifier("household.leave.justYou")
    }

    /// One thing that stays or goes: one stop for VoiceOver.
    private func thing(_ sprite: WorldSprite, _ title: LocalizedStringResource, detail: LocalizedStringResource?) -> some View {
        HouseholdStillRow(label: HouseholdRowLabel(icon: .sprite(sprite), title: Text(title), detail: detail.map { Text($0) }))
    }
}
