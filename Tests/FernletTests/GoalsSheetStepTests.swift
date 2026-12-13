import Testing
@testable import Fernlet

/// Plan goals' one bottom button (owner, 2026-12-12: the goal type can be changed from Move): a goal type
/// changed on its own is saved straight away, and anything that shapes the goals still goes through Craft.
struct GoalsSheetStepTests {
    @Test func aGoalTypeChangedOnItsOwnIsSaved() {
        #expect(GoalsSheetStep.next(hasProposal: false, changedGoalType: true, editedPlan: false) == .saveGoalType)
    }

    @Test func anUntouchedOrEditedPlanIsCrafted() {
        #expect(GoalsSheetStep.next(hasProposal: false, changedGoalType: false, editedPlan: false) == .craft)
        #expect(GoalsSheetStep.next(hasProposal: false, changedGoalType: false, editedPlan: true) == .craft)
        #expect(GoalsSheetStep.next(hasProposal: false, changedGoalType: true, editedPlan: true) == .craft)
    }

    @Test func aCraftedSetIsAcceptedWhateverElseChanged() {
        for changed in [true, false] {
            for edited in [true, false] {
                #expect(GoalsSheetStep.next(hasProposal: true, changedGoalType: changed, editedPlan: edited) == .accept)
            }
        }
    }
}
