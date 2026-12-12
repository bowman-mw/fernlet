// HouseholdNameReport.swift
// Fernlet
//
// A reported household name (`rp2`: "It shows as “Household” on this device from now on. The others still see
// it, and the report stays on your device."). The report is a mark on this device only, in the household's own
// folder beside the line marks, so it goes with the household: Delete Everything, Forget here and a new
// household remove it. Nothing is sent, and a rename does not bring the name back here.

import Foundation

nonisolated extension HouseholdPlace {
    /// The report's file name inside the household's folder.
    static let nameReportFileName = "ReportedName"

    /// The report's file.
    var nameReportFile: URL { folder.appendingPathComponent(Self.nameReportFileName) }

    /// Whether this device reported the household's name.
    var nameIsReported: Bool {
        FileManager.default.fileExists(atPath: nameReportFile.path)
    }

    /// Notes the report, only where the household's folder exists. Returns whether it is written down.
    @discardableResult
    func noteNameReported() -> Bool {
        guard FileManager.default.fileExists(atPath: folder.path) else { return false }
        do {
            try Data().write(to: nameReportFile, options: [.atomic, .completeFileProtection])
            return true
        } catch {
            return false
        }
    }

    /// Removes the report. Returns whether it is gone.
    func removeNameReport() -> Bool {
        guard nameIsReported else { return true }
        do {
            try FileManager.default.removeItem(at: nameReportFile)
            return true
        } catch {
            return false
        }
    }
}
