// HouseholdGymCopy+Equipment.swift
// Fernlet
//
// "The weight bench isn't in the home gym now" for every piece of equipment (household step 3d): one whole sentence each, because
// the article, the verb and the gender differ from piece to piece in Spanish. Only the weight bench's was on the approved drawings;
// the others follow it.

import FernletDomainModel
import Foundation

nonisolated extension HouseholdGymCopy {
    /// Over today's plan: `item` was taken off the household's list and the plan uses it.
    static func gone(_ item: GymEquipment) -> LocalizedStringResource {
        switch item.category {
        case .cardio: goneCardio(item)
        case .freeWeights: goneFreeWeights(item)
        case .machines: goneMachine(item) ?? goneOtherMachine(item)
        case .functional: goneFunctional(item)
        case .recovery: goneRecovery(item)
        }
    }

    private static func goneCardio(_ item: GymEquipment) -> LocalizedStringResource {
        switch item {
        case .treadmill:
            LocalizedStringResource("household.gym.gone.treadmill", defaultValue: "The treadmill isn't in the home gym now",
                                    comment: "Over today's plan: this piece of equipment was taken off the household's list, and the plan uses it. NEW, after the weight bench's")
        case .exerciseBike:
            LocalizedStringResource("household.gym.gone.exerciseBike", defaultValue: "The exercise bike isn't in the home gym now",
                                    comment: "Over today's plan: this piece of equipment was taken off the household's list, and the plan uses it. NEW, after the weight bench's")
        case .rowingMachine:
            LocalizedStringResource("household.gym.gone.rowingMachine", defaultValue: "The rowing machine isn't in the home gym now",
                                    comment: "Over today's plan: this piece of equipment was taken off the household's list, and the plan uses it. NEW, after the weight bench's")
        case .elliptical:
            LocalizedStringResource("household.gym.gone.elliptical", defaultValue: "The elliptical isn't in the home gym now",
                                    comment: "Over today's plan: this piece of equipment was taken off the household's list, and the plan uses it. NEW, after the weight bench's")
        case .stairClimber:
            LocalizedStringResource("household.gym.gone.stairClimber", defaultValue: "The stair climber isn't in the home gym now",
                                    comment: "Over today's plan: this piece of equipment was taken off the household's list, and the plan uses it. NEW, after the weight bench's")
        default: goneSeveral
        }
    }

    private static func goneFreeWeights(_ item: GymEquipment) -> LocalizedStringResource {
        switch item {
        case .dumbbells:
            LocalizedStringResource("household.gym.gone.dumbbells", defaultValue: "The dumbbells aren't in the home gym now",
                                    comment: "Over today's plan: this piece of equipment was taken off the household's list, and the plan uses it. NEW, after the weight bench's")
        case .barbell:
            LocalizedStringResource("household.gym.gone.barbell", defaultValue: "The barbell isn't in the home gym now",
                                    comment: "Over today's plan: this piece of equipment was taken off the household's list, and the plan uses it. NEW, after the weight bench's")
        case .kettlebells:
            LocalizedStringResource("household.gym.gone.kettlebells", defaultValue: "The kettlebells aren't in the home gym now",
                                    comment: "Over today's plan: this piece of equipment was taken off the household's list, and the plan uses it. NEW, after the weight bench's")
        case .weightPlates:
            LocalizedStringResource("household.gym.gone.weightPlates", defaultValue: "The weight plates aren't in the home gym now",
                                    comment: "Over today's plan: this piece of equipment was taken off the household's list, and the plan uses it. NEW, after the weight bench's")
        case .weightBench:
            LocalizedStringResource("household.gym.gone.weightBench", defaultValue: "The weight bench isn't in the home gym now",
                                    comment: "Over today's plan: this piece of equipment was taken off the household's list, and the plan uses it.")
        case .trapBar:
            LocalizedStringResource("household.gym.gone.trapBar", defaultValue: "The trap bar isn't in the home gym now",
                                    comment: "Over today's plan: this piece of equipment was taken off the household's list, and the plan uses it. NEW, after the weight bench's")
        default: goneSeveral
        }
    }

    private static func goneMachine(_ item: GymEquipment) -> LocalizedStringResource? {
        switch item {
        case .cableMachine:
            LocalizedStringResource("household.gym.gone.cableMachine", defaultValue: "The cable machine isn't in the home gym now",
                                    comment: "Over today's plan: this piece of equipment was taken off the household's list, and the plan uses it. NEW, after the weight bench's")
        case .latPulldown:
            LocalizedStringResource("household.gym.gone.latPulldown", defaultValue: "The lat pulldown machine isn't in the home gym now",
                                    comment: "Over today's plan: this piece of equipment was taken off the household's list, and the plan uses it. NEW, after the weight bench's")
        case .legPress:
            LocalizedStringResource("household.gym.gone.legPress", defaultValue: "The leg press isn't in the home gym now",
                                    comment: "Over today's plan: this piece of equipment was taken off the household's list, and the plan uses it. NEW, after the weight bench's")
        case .smithMachine:
            LocalizedStringResource("household.gym.gone.smithMachine", defaultValue: "The Smith machine isn't in the home gym now",
                                    comment: "Over today's plan: this piece of equipment was taken off the household's list, and the plan uses it. NEW, after the weight bench's")
        case .chestPress:
            LocalizedStringResource("household.gym.gone.chestPress", defaultValue: "The chest press machine isn't in the home gym now",
                                    comment: "Over today's plan: this piece of equipment was taken off the household's list, and the plan uses it. NEW, after the weight bench's")
        case .legExtension:
            LocalizedStringResource("household.gym.gone.legExtension", defaultValue: "The leg extension machine isn't in the home gym now",
                                    comment: "Over today's plan: this piece of equipment was taken off the household's list, and the plan uses it. NEW, after the weight bench's")
        case .legCurl:
            LocalizedStringResource("household.gym.gone.legCurl", defaultValue: "The leg curl machine isn't in the home gym now",
                                    comment: "Over today's plan: this piece of equipment was taken off the household's list, and the plan uses it. NEW, after the weight bench's")
        case .hackSquat:
            LocalizedStringResource("household.gym.gone.hackSquat", defaultValue: "The hack squat machine isn't in the home gym now",
                                    comment: "Over today's plan: this piece of equipment was taken off the household's list, and the plan uses it. NEW, after the weight bench's")
        case .standingCalfRaise:
            LocalizedStringResource("household.gym.gone.standingCalfRaise", defaultValue: "The standing calf raise machine isn't in the home gym now",
                                    comment: "Over today's plan: this piece of equipment was taken off the household's list, and the plan uses it. NEW, after the weight bench's")
        default: nil
        }
    }

    private static func goneOtherMachine(_ item: GymEquipment) -> LocalizedStringResource {
        switch item {
        case .seatedCalfRaise:
            LocalizedStringResource("household.gym.gone.seatedCalfRaise", defaultValue: "The seated calf raise machine isn't in the home gym now",
                                    comment: "Over today's plan: this piece of equipment was taken off the household's list, and the plan uses it. NEW, after the weight bench's")
        case .shoulderPressMachine:
            LocalizedStringResource("household.gym.gone.shoulderPressMachine", defaultValue: "The shoulder press machine isn't in the home gym now",
                                    comment: "Over today's plan: this piece of equipment was taken off the household's list, and the plan uses it. NEW, after the weight bench's")
        case .seatedRowMachine:
            LocalizedStringResource("household.gym.gone.seatedRowMachine", defaultValue: "The seated row machine isn't in the home gym now",
                                    comment: "Over today's plan: this piece of equipment was taken off the household's list, and the plan uses it. NEW, after the weight bench's")
        case .pecDeck:
            LocalizedStringResource("household.gym.gone.pecDeck", defaultValue: "The pec deck isn't in the home gym now",
                                    comment: "Over today's plan: this piece of equipment was taken off the household's list, and the plan uses it. NEW, after the weight bench's")
        case .preacherCurl:
            LocalizedStringResource("household.gym.gone.preacherCurl", defaultValue: "The preacher curl machine isn't in the home gym now",
                                    comment: "Over today's plan: this piece of equipment was taken off the household's list, and the plan uses it. NEW, after the weight bench's")
        case .assistedPullUpDip:
            LocalizedStringResource("household.gym.gone.assistedPullUpDip", defaultValue: "The assisted pull-up and dip machine isn't in the home gym now",
                                    comment: "Over today's plan: this piece of equipment was taken off the household's list, and the plan uses it. NEW, after the weight bench's")
        case .hipAbductionAdduction:
            LocalizedStringResource("household.gym.gone.hipAbductionAdduction", defaultValue: "The hip abduction and adduction machine isn't in the home gym now",
                                    comment: "Over today's plan: this piece of equipment was taken off the household's list, and the plan uses it. NEW, after the weight bench's")
        case .rotaryTorso:
            LocalizedStringResource("household.gym.gone.rotaryTorso", defaultValue: "The rotary torso machine isn't in the home gym now",
                                    comment: "Over today's plan: this piece of equipment was taken off the household's list, and the plan uses it. NEW, after the weight bench's")
        default: goneNewerMachine(item)
        }
    }

    private static func goneNewerMachine(_ item: GymEquipment) -> LocalizedStringResource {
        switch item {
        case .bicepsCurlMachine:
            LocalizedStringResource("household.gym.gone.bicepsCurlMachine", defaultValue: "The biceps curl machine isn't in the home gym now",
                                    comment: "Over today's plan: this piece of equipment was taken off the household's list, and the plan uses it. NEW, after the weight bench's")
        case .lateralRaiseMachine:
            LocalizedStringResource("household.gym.gone.lateralRaiseMachine", defaultValue: "The lateral raise machine isn't in the home gym now",
                                    comment: "Over today's plan: this piece of equipment was taken off the household's list, and the plan uses it. NEW, after the weight bench's")
        case .shrugMachine:
            LocalizedStringResource("household.gym.gone.shrugMachine", defaultValue: "The shrug machine isn't in the home gym now",
                                    comment: "Over today's plan: this piece of equipment was taken off the household's list, and the plan uses it. NEW, after the weight bench's")
        case .highRowMachine:
            LocalizedStringResource("household.gym.gone.highRowMachine", defaultValue: "The high row machine isn't in the home gym now",
                                    comment: "Over today's plan: this piece of equipment was taken off the household's list, and the plan uses it. NEW, after the weight bench's")
        case .gluteKickbackMachine:
            LocalizedStringResource("household.gym.gone.gluteKickbackMachine", defaultValue: "The glute kickback machine isn't in the home gym now",
                                    comment: "Over today's plan: this piece of equipment was taken off the household's list, and the plan uses it. NEW, after the weight bench's")
        case .tricepsExtensionMachine:
            LocalizedStringResource("household.gym.gone.tricepsExtensionMachine", defaultValue: "The triceps extension machine isn't in the home gym now",
                                    comment: "Over today's plan: this piece of equipment was taken off the household's list, and the plan uses it. NEW, after the weight bench's")
        default: goneSeveral
        }
    }

    private static func goneFunctional(_ item: GymEquipment) -> LocalizedStringResource {
        switch item {
        case .pullUpBar:
            LocalizedStringResource("household.gym.gone.pullUpBar", defaultValue: "The pull-up bar isn't in the home gym now",
                                    comment: "Over today's plan: this piece of equipment was taken off the household's list, and the plan uses it. NEW, after the weight bench's")
        case .squatRack:
            LocalizedStringResource("household.gym.gone.squatRack", defaultValue: "The squat rack isn't in the home gym now",
                                    comment: "Over today's plan: this piece of equipment was taken off the household's list, and the plan uses it. NEW, after the weight bench's")
        case .resistanceBands:
            LocalizedStringResource("household.gym.gone.resistanceBands", defaultValue: "The resistance bands aren't in the home gym now",
                                    comment: "Over today's plan: this piece of equipment was taken off the household's list, and the plan uses it. NEW, after the weight bench's")
        case .medicineBall:
            LocalizedStringResource("household.gym.gone.medicineBall", defaultValue: "The medicine ball isn't in the home gym now",
                                    comment: "Over today's plan: this piece of equipment was taken off the household's list, and the plan uses it. NEW, after the weight bench's")
        case .battleRopes:
            LocalizedStringResource("household.gym.gone.battleRopes", defaultValue: "The battle ropes aren't in the home gym now",
                                    comment: "Over today's plan: this piece of equipment was taken off the household's list, and the plan uses it. NEW, after the weight bench's")
        case .dipBars:
            LocalizedStringResource("household.gym.gone.dipBars", defaultValue: "The dip bars aren't in the home gym now",
                                    comment: "Over today's plan: this piece of equipment was taken off the household's list, and the plan uses it. NEW, after the weight bench's")
        case .lowBar:
            LocalizedStringResource("household.gym.gone.lowBar", defaultValue: "The low bar isn't in the home gym now",
                                    comment: "Over today's plan: this piece of equipment was taken off the household's list, and the plan uses it. NEW, after the weight bench's")
        case .abWheel:
            LocalizedStringResource("household.gym.gone.abWheel", defaultValue: "The ab wheel isn't in the home gym now",
                                    comment: "Over today's plan: this piece of equipment was taken off the household's list, and the plan uses it. NEW, after the weight bench's")
        case .sled:
            LocalizedStringResource("household.gym.gone.sled", defaultValue: "The sled isn't in the home gym now",
                                    comment: "Over today's plan: this piece of equipment was taken off the household's list, and the plan uses it. NEW, after the weight bench's")
        default: goneSeveral
        }
    }

    private static func goneRecovery(_ item: GymEquipment) -> LocalizedStringResource {
        switch item {
        case .yogaMat:
            LocalizedStringResource("household.gym.gone.yogaMat", defaultValue: "The yoga mat isn't in the home gym now",
                                    comment: "Over today's plan: this piece of equipment was taken off the household's list, and the plan uses it. NEW, after the weight bench's")
        case .foamRoller:
            LocalizedStringResource("household.gym.gone.foamRoller", defaultValue: "The foam roller isn't in the home gym now",
                                    comment: "Over today's plan: this piece of equipment was taken off the household's list, and the plan uses it. NEW, after the weight bench's")
        default: goneSeveral
        }
    }
}
