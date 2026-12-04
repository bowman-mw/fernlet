// HouseholdNameSheet.swift
// Fernlet
//
// The household's name (household spec section 15, `name`): the field, who can change it, Report this name
// (`rp2`: it shows as Household on this device from then on), and Save. Anyone here can change the name, and
// everyone sees the new one.

import FernletDomainModel
import FernletUI
import SwiftUI

/// The household's name sheet.
struct HouseholdNameSheet: View {
    /// The name as this device shows it now.
    let name: String
    /// Whether a test scene opens Report this name with the sheet.
    var asksToReport = false
    /// Save, with the new name trimmed.
    let rename: (String) -> Void
    /// Report this name, with the reason chosen.
    let reportName: (ReportReason) -> Void

    /// The longest name the field takes, as a hangout's.
    static let maxNameLength = 40

    @State private var typed = ""
    @State private var reporting = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    SheetField(verbatim: AddressedCopy.plain(HouseholdPageCopy.name), namesControl: true) {
                        TextField(text: Binding(get: { typed }, set: { typed = String($0.prefix(Self.maxNameLength)) }),
                                  prompt: .fieldPrompt(verbatim: name)) {
                            Text(HouseholdPageCopy.name)
                        }
                        .sheetTextInput()
                        .accessibilityIdentifier("household.name.field")
                    }
                    HouseholdNote(text: Text(HouseholdPageCopy.nameNote))
                    FernletFramedSection(header: nil) {
                        HouseholdButtonRow(label: HouseholdRowLabel(title: Text(HouseholdPageCopy.reportName), destructive: true),
                                           opens: false) { reporting = true }
                            .accessibilityIdentifier("household.name.report")
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
            }
            SheetSaveBar(disabled: trimmed.isEmpty || trimmed == name) {
                rename(trimmed)
                dismiss()
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            SheetHeader(title: Text(HouseholdPageCopy.nameTitle), onCancel: { dismiss() })
        }
        .modifier(HouseholdReportNamePrompt(isPresented: $reporting) { reason in
            reportName(reason)
            dismiss()
        })
        .onAppear {
            typed = String(name.prefix(Self.maxNameLength))
            if asksToReport { reporting = true }
        }
        .fernletSheet()
    }

    /// The name as it would be saved.
    private var trimmed: String {
        String(typed.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.maxNameLength))
    }
}

/// "Report this name?" (`rp2`): one destructive button per reason, then Cancel.
struct HouseholdReportNamePrompt: ViewModifier {
    @Binding var isPresented: Bool
    /// Files the report with the reason chosen.
    let report: (ReportReason) -> Void

    func body(content: Content) -> some View {
        content.fernletPrompt(Text(HouseholdPageCopy.reportNameTitle), isPresented: $isPresented, tone: .serious) {
            for reason in ReportReason.allCases {
                FernletPromptButton(Text(verbatim: reason.label), role: .destructive) { report(reason) }
            }
            FernletPromptButton("Cancel", role: .cancel) {}
        } message: {
            Text(HouseholdPageCopy.reportNameLine)
        }
    }
}
