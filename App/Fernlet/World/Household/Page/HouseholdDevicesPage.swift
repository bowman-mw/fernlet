// HouseholdDevicesPage.swift
// Fernlet
//
// Your devices (household spec section 15, `devices`, `rmdev`): this person's devices in the household, this one
// first. A device that hasn't opened the household has its notice with Show the code and Remove. Remove this
// device is offered only once another device of this person's has opened the household (spec section 18); until
// then it stays dimmed with the reason under it. Back reads Household.

import FernletLook
import FernletUI
import SwiftUI

/// Your devices.
struct HouseholdDevicesPage: View, Equatable {
    /// The household as the screens read it.
    let model: HouseholdScreenModel
    /// What the buttons do.
    let handlers: HouseholdPageHandlers
    /// Whether a test scene opens Remove this device's prompt with the page.
    var asksToRemove = false
    /// The page came on screen, and went.
    let shown: () -> Void
    let hidden: () -> Void

    @State private var removing = false
    @State private var askApplied = false

    /// Equal on what it draws.
    static func == (lhs: HouseholdDevicesPage, rhs: HouseholdDevicesPage) -> Bool {
        lhs.model == rhs.model && lhs.asksToRemove == rhs.asksToRemove
    }

    var body: some View {
        HouseholdPageColumn {
            FernletFramedSection(header: nil) {
                ForEach(model.myDevices) { device in row(device) }
            }
            ForEach(model.myDevices.filter { !$0.isThisDevice && $0.hasOpened == false }) { device in
                notOpenedNotice(device)
            }
            HouseholdNote(text: Text(HouseholdPageCopy.devicesNote))
            HouseholdPageButton(title: Text(HouseholdPageCopy.addAnotherDevice), sprite: WorldSprites.plus, action: handlers.addDevice)
            if model.otherDevice != nil { removeSection }
        }
        .fernletPushedPage(HouseholdPageCopy.yourDevices)
        .modifier(HouseholdRemoveDevicePrompt(isPresented: $removing, model: model, remove: handlers.removeThisDevice))
        .onAppear {
            shown()
            if asksToRemove, !askApplied, model.mayRemoveThisDevice {
                askApplied = true
                removing = true
            }
        }
        .onDisappear(perform: hidden)
        .accessibilityIdentifier("household.devices")
    }

    /// One device: this one says so, another says when it hasn't opened the household.
    @ViewBuilder
    private func row(_ device: HouseholdDevice) -> some View {
        let icon = HouseholdRowIcon.sprite(HouseholdPageSprites.device(device.kind))
        if device.isThisDevice {
            HouseholdStillRow(label: HouseholdRowLabel(icon: icon, title: Text(HouseholdPageCopy.thisDevice(model.thisWord))))
        } else if device.hasOpened == false {
            // Its chevron shows the code again, as the notice under the list does.
            HouseholdButtonRow(label: HouseholdRowLabel(icon: icon, title: Text(verbatim: name(device)),
                                                        detail: Text(HouseholdPageCopy.notOpenedYet))) {
                handlers.showCode(device)
            }
        } else {
            HouseholdStillRow(label: HouseholdRowLabel(icon: icon, title: Text(verbatim: name(device))))
        }
    }

    /// "The iPad hasn't opened the household", with Show the code and Remove.
    private func notOpenedNotice(_ device: HouseholdDevice) -> some View {
        HouseholdNoticeCard(sprite: HouseholdPageSprites.device(device.kind),
                            title: Text(HouseholdPageCopy.notOpenedTitle(HouseholdPageCopy.deviceWord(device.kind))),
                            detail: Text(HouseholdPageCopy.notOpenedLine), buttons: {
            HouseholdNoticeButtons {
                HouseholdSmallButton(title: Text(HouseholdPageCopy.showTheCode), kind: .primary) { handlers.showCode(device) }
                HouseholdSmallButton(title: Text("Remove")) { handlers.removeDevice(device) }
            }
        })
    }

    /// Remove this device: dimmed, with the reason under it, until another device has opened the household.
    private var removeSection: some View {
        FernletFramedSection(header: nil,
                             footer: model.mayRemoveThisDevice ? nil
                                 : Text(HouseholdPageCopy.removeLater(model.thisWord, other: model.otherWord))) {
            HouseholdButtonRow(label: HouseholdRowLabel(title: Text(HouseholdPageCopy.removeThisDevice), destructive: true),
                               opens: false) { removing = true }
                .disabled(!model.mayRemoveThisDevice)
                .accessibilityIdentifier("household.devices.removeThis")
        }
    }

    /// Another device's row name.
    private func name(_ device: HouseholdDevice) -> String {
        HouseholdPageFormat.deviceName(device, among: model.myDevices)
    }
}

/// "Remove this iPad?" (`rmdev`): Remove this iPad, Keep it.
struct HouseholdRemoveDevicePrompt: ViewModifier {
    @Binding var isPresented: Bool
    let model: HouseholdScreenModel
    /// Removes this device.
    let remove: () -> Void

    func body(content: Content) -> some View {
        content.fernletPrompt(Text(HouseholdPageCopy.removeTitle(model.thisWord)), isPresented: $isPresented, tone: .serious) {
            FernletPromptButton(Text(HouseholdPageCopy.removeButton(model.thisWord)), role: .destructive, action: remove)
            FernletPromptButton(Text(HouseholdPageCopy.keepIt), role: .cancel) {}
        } message: {
            HouseholdPromptText.paragraphs([
                HouseholdPageCopy.removeLine(model.thisWord, other: model.otherWord, household: model.householdWord),
                HouseholdPageCopy.removeFirst(model.householdWord, other: model.otherWord)
            ])
        }
    }
}
