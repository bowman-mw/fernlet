import FernletDomainModel

extension WidgetCompanionState {
    init(_ state: CompanionState) {
        switch state {
        case .thriving: self = .thriving
        case .okay: self = .okay
        case .tired: self = .tired
        case .resting: self = .resting
        case .sick: self = .sick
        }
    }
}
