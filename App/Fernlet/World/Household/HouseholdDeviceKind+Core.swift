// HouseholdDeviceKind+Core.swift
// Fernlet
//
// The screens' device kind (`HouseholdDeviceKind`, `HouseholdScreenModel.swift`) beside the core's
// (`FernletHousehold.HouseholdDeviceKind`, the byte code 1 carries and each device's own row says): the same three
// cases, one bridge each way, for the codes, the session's own row and Your devices (household step 2c).

import FernletHousehold

nonisolated extension HouseholdDeviceKind {
    /// The core's kind for this one, as code 1 carries it.
    var coreKind: FernletHousehold.HouseholdDeviceKind {
        switch self {
        case .iPhone: .iPhone
        case .iPad: .iPad
        case .unknown: .unknown
        }
    }

    /// The screens' kind for one the core read.
    init(coreKind: FernletHousehold.HouseholdDeviceKind) {
        switch coreKind {
        case .iPhone: self = .iPhone
        case .iPad: self = .iPad
        case .unknown: self = .unknown
        }
    }
}
