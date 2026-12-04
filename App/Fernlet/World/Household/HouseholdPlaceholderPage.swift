// HouseholdPlaceholderPage.swift
// Fernlet
//
// Settings › Household while the approved pages are being built (household step 2c): a DEBUG-only readout of
// the screen model, so the foundation and its test scenes can be looked at on a simulator. The real pages
// replace it. Nothing here is in a shipping build, and nothing here changes the household.

#if DEBUG
import FernletHousehold
import FernletUI
import SwiftUI

/// The DEBUG stand-in for the household page: the screen model, field by field.
struct HouseholdPlaceholderPage: View {
    /// The household as the screens read it.
    let household: HouseholdState
    /// Reports the page opening and closing to the refresher.
    let opened: () -> Void
    /// See ``opened``.
    let closed: () -> Void

    var body: some View {
        let model = household.model
        Form {
            Section {
                Text(verbatim: "\(model.standing)")
                model.title.label
                Text(verbatim: "Sharing: \(model.sharing) · device: \(model.thisDevice.rawValue) · meets people: \(model.canMeetPeople)")
            }
            Section {
                ForEach(model.people) { person in
                    Text(verbatim: Self.line(for: person))
                }
            }
            Section {
                ForEach(model.myDevices) { device in
                    Text(verbatim: "\(device.kind.rawValue)\(device.isThisDevice ? " (this)" : "") opened: \(String(describing: device.hasOpened))")
                }
                Text(verbatim: "May remove this device: \(model.mayRemoveThisDevice)")
            }
            Section {
                ForEach(model.lines) { line in Text(verbatim: "\(line)") }
                Text(verbatim: "Date line: \(model.showsDateLine) · notices: \(model.notices)")
                Text(verbatim: model.parts.map { "\($0.part.rawValue) \($0.isOn ? "on" : "off")" }.joined(separator: ", "))
                Text(verbatim: "\(model.counts)")
            }
        }
        .fernletPushedPage(HouseholdCopy.title)
        .onAppear(perform: opened)
        .onDisappear(perform: closed)
    }

    /// One person, as a line of text.
    private static func line(for person: HouseholdPerson) -> String {
        let name = person.isMe ? "You" : person.name ?? "(no name yet)"
        let met = person.lastCaughtUp.map { " · last caught up \($0.formatted(date: .abbreviated, time: .omitted))" } ?? ""
        return name + met + (person.isBlocked ? " · blocked" : "")
    }
}
#endif
