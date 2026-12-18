// CoachPlanExerciseAliases.swift
// FernletDomainModel
//
// The other names a written plan uses for a bundled exercise, for `CoachPlanExerciseMatcher` only. The
// picker keeps its own shorter list (`WorkoutExerciseCatalog.searchAliases`), which this adds to.

import Foundation

extension CoachPlanExerciseMatcher {

    /// Names a plan's author uses for a bundled exercise, keyed by its frozen catalog name.
    ///
    /// FROZEN English matching inputs, never display text. A name belongs here only when a coach would
    /// call the two the same lift with the same tool: a "Seated leg curl" is logged as the Leg curl, but
    /// a Pendlay row is not listed, so the person is asked. Names that differ only by the tool, word
    /// order, a plural or gym shorthand need no line; the matcher reads those itself.
    static let planAliases: [String: [String]] = [
        "Back squat": ["barbell squat", "high-bar squat", "low-bar squat", "high-bar back squat", "low-bar back squat"],
        "Barbell curl": ["barbell biceps curl", "standing barbell curl", "EZ-bar curl"],
        "Barbell row": ["bent-over row", "bent-over barbell row"],
        "Biceps curl": ["dumbbell curl", "standing dumbbell curl", "alternating dumbbell curl", "seated dumbbell curl"],
        "Bodyweight squat": ["air squat"],
        "Bulgarian split squat": ["rear-foot-elevated split squat"],
        "Cable curl": ["cable biceps curl", "standing cable curl"],
        "Cable fly": ["cable crossover", "standing cable fly", "cable chest fly"],
        "Cable overhead triceps extension": ["overhead rope triceps extension", "overhead cable extension", "rope overhead triceps extension"],
        "Cable row": ["seated cable row", "low cable row"],
        "Chest press machine": ["seated chest press machine", "seated machine chest press"],
        "Chest-supported dumbbell row": ["incline dumbbell row"],
        "Close-grip bench": ["close-grip bench press"],
        "Dip": ["parallel bar dip", "chest dip", "triceps dip"],
        "Dumbbell bench press": ["dumbbell chest press"],
        "Dumbbell fly": ["dumbbell chest fly"],
        "Dumbbell kickback": ["triceps kickback", "dumbbell triceps kickback"],
        "Dumbbell row": ["single-arm dumbbell row", "single-arm row"],
        "Dumbbell shoulder press": ["seated dumbbell shoulder press", "standing dumbbell shoulder press",
                                    "dumbbell overhead press", "seated dumbbell press"],
        "Face pull": ["rope face pull", "cable rope face pull"],
        "Farmer's carry": ["farmer's walk"],
        "Hyperextension": ["back extension", "45 degree back extension", "45 degree hyperextension"],
        "Lat pulldown": ["wide-grip lat pulldown", "wide-grip pulldown"],
        "Lateral raise": ["side lateral raise", "standing lateral raise"],
        "Leg curl": ["lying leg curl", "seated leg curl", "lying hamstring curl", "seated hamstring curl"],
        "Leg extension": ["seated leg extension"],
        "Machine shoulder press": ["seated machine shoulder press"],
        "Overhead press": ["barbell shoulder press", "military press", "standing overhead press", "strict press",
                           "standing barbell overhead press", "standing barbell shoulder press"],
        "Pec deck": ["pec deck fly", "pec deck machine", "machine fly", "machine chest fly"],
        "Plank": ["front plank", "forearm plank", "plank hold"],
        "Pull-up": ["wide-grip pull-up"],
        "Rear delt fly": ["reverse fly", "bent-over reverse fly", "rear delt raise", "bent-over rear delt fly"],
        "Reverse pec deck": ["reverse pec deck fly", "rear delt machine", "machine rear delt fly", "machine reverse fly"],
        "Rowing machine": ["row erg", "rower", "rowing erg", "rowing"],
        "Skullcrusher": ["lying triceps extension", "EZ-bar skullcrusher", "barbell lying triceps extension"],
        "Stair climber": ["stairmaster", "stepmill"],
        "Stationary bike": ["exercise bike", "upright bike"],
        "Triceps pushdown": ["rope pushdown", "triceps rope pushdown", "rope triceps pushdown", "cable pushdown",
                             "cable rope pushdown", "cable rope triceps pushdown"],
    ]
}
