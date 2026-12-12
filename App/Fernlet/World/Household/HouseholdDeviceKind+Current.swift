// HouseholdDeviceKind+Current.swift
// Fernlet
//
// Whether this device is an iPhone or an iPad, for the household's words ("This iPhone", "on your iPad").
// Read from the hardware model, never the interface idiom: an iPhone-only app on an iPad may report the
// phone idiom. NOT YET TRIED ON A REAL IPAD (household plan, part 6): owed before it is promised.

import Darwin
import Foundation

nonisolated extension HouseholdDeviceKind {
    /// This device.
    static var current: HouseholdDeviceKind {
        let simulated = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"]
        return kind(ofModel: simulated ?? hardwareModel())
    }

    /// The kind a hardware model names ("iPhone17,1", "iPad16,3").
    static func kind(ofModel model: String) -> HouseholdDeviceKind {
        if model.hasPrefix("iPhone") { return .iPhone }
        if model.hasPrefix("iPad") { return .iPad }
        return .unknown
    }

    /// The hardware model, or empty when it cannot be read.
    private static func hardwareModel() -> String {
        var size = 0
        guard sysctlbyname("hw.machine", nil, &size, nil, 0) == 0, size > 0, size <= 256 else { return "" }
        var bytes = [CChar](repeating: 0, count: size)
        guard sysctlbyname("hw.machine", &bytes, &size, nil, 0) == 0 else { return "" }
        return String(decoding: bytes.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }
}
