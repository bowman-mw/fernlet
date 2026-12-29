// MeshP10HonestyAcceptanceTests.swift
// FernletTests
//
// Network migration **P10's acceptance battery, clause (5)** (launcher item 9): the HONESTY suite —
// what P10 did not prove, asserted rather than said.
//
// Every row below is an assertion over the code, the tests or the workflow, never over a planning note
// (2026-12-23): where a source fact can stand in for an execution, the substitution is named out loud
// rather than left to be inferred.
//
// **Four things only a device can show, and P10 shows none of them:**
// 1. the real `SystemCompanionRefreshScheduler` registration ACCEPTED by `BGTaskScheduler` on a
//    phone — every tier-1 cell in this battery drives a fake;
// 2. a submission GRANTED and the task actually launched by iOS, which no test can make happen;
// 3. the expiration handler firing on the real `SystemCompanionRefreshTaskHandle`, hopped from no
//    actor at all by the framework;
// 4. a chain surviving a cold launch — the pending request the system holds is the mechanism's only
//    durable state, and nothing in this process can observe it.
//
// **What a Simulator could show was almost nothing.** Registration is accepted, and everything after it is
// refused, the submission with the same `BGTaskSchedulerErrorDomain` code 1 that P8 found for the
// continuation path. So no machine but a phone can run the rest.
//
// Neither determinism digest moves and neither is spelled here contiguously: each keeps its ONE
// home in `MeshP5AcceptanceTests`, and the gate that runs this battery re-runs the determinism
// suites, which is where a moved digest actually reddens.

import Foundation
import Testing

/// **Clause (5): honesty.** What P10 did not prove.
@Suite(.serialized)
struct MeshP10HonestyAcceptanceTests {

    /// **Every clause suite of this battery is declared, and is named once on the mesh step.**
    ///
    /// `everyMeshAcceptanceBatteryIsGated` demands the five by SHAPE — that is exactly why they are
    /// named `MeshP10<Clause>AcceptanceTests` — but it says nothing about duplicates, and a suite
    /// named twice on one line runs its tests twice and inflates the step's measured floor by a
    /// number nobody can decompose afterwards.
    @Test func everyClauseSuiteIsDeclaredAndNamedOnceOnTheMeshStep() throws {
        let workflow = try RepoRoot.source(MeshP10Acceptance.workflowPath)
        let steps = CIGateSelectorBoundaryTests.gatedSteps(in: workflow).filter { $0.label == "mesh-batteries" }
        #expect(steps.count == 1, "one mesh-batteries step")
        let listed = steps.first?.suites ?? []
        let named = Set(listed)
        let declared = try CIGateSelectorBoundaryTests.declaredTopLevelTypes()

        // R2: bounded by the five clause names.
        for clause in MeshP10Acceptance.clauseSuites {
            #expect(declared.contains(clause), """
                `\(clause)` is declared by no file in Tests/FernletTests — a selector naming it \
                would match nothing and the step would pass having run zero of its tests
                """)
            #expect(named.contains(clause), "P10 clause suite `\(clause)` is not on the mesh-batteries step")
        }
        #expect(listed.count == named.count,
                "no suite is named twice — a duplicate selector runs its tests twice and inflates the floor")
    }

    /// **Neither determinism digest moved, nor left its one home.**
    ///
    /// Nothing in P10 touches `MeshConvergenceSchedule`, `MeshRoutedScheduleOverlay` or
    /// `MeshScheduleEvent` — this phase never enters `ProximityKit` at all — so both digests are
    /// UNCHANGED, and a move is a red rather than a re-pin. Each is spelled split here so this file
    /// is not itself a second home, and the last assertion proves that split rather than trusting it.
    @Test func neitherDeterminismDigestMovedNorLeftItsOneHome() throws {
        let tests = try MeshP7Acceptance.testTreeSources()
        #expect(tests.count >= 280, "the test-target scan lost its files (351 when this was measured)")
        #expect(MeshP7Acceptance.homes(of: "ca898" + "bcc", in: tests) == ["MeshP5AcceptanceTests.swift"],
                "the schedule digest has exactly one home, and this file's split spelling is not a second")
        #expect(MeshP7Acceptance.homes(of: "594b6" + "f77", in: tests) == ["MeshP5AcceptanceTests.swift"],
                "and so does the overlay digest — a move is a red, never a re-pin")
        let me = MeshRoutedSourceScan.codeOnly(
            try RepoRoot.source("Tests/FernletTests/MeshP10HonestyAcceptanceTests.swift"))
        let spellsADigest = me.contains("ca898" + "bcc") || me.contains("594b6" + "f77")
        #expect(!spellsADigest, "and P10's battery spells neither contiguously")
    }

    /// **The production conformers are built by nothing in either test target, and their device rows
    /// are owed to a phone.** The scan reads the app's unit tests (`MeshP7Acceptance.testTreeSources()`,
    /// at its floor); ProximityKit's package tests cannot name the app's types (their imports are the
    /// package's alone), so they build neither.
    ///
    /// This is the honest statement of what tier 1 covers, made MECHANICALLY instead of in prose.
    /// `SystemCompanionRefreshScheduler` and `SystemCompanionRefreshTaskHandle` are the only parts
    /// of the mechanism that touch `BGTaskScheduler` and `BGAppRefreshTask`; if no test constructs
    /// either, then no test has ever seen a registration accepted, a submission granted, a task
    /// launched or an expiration handler fired — which is precisely the claim, and it stops being
    /// true the moment somebody writes `SystemCompanionRefreshScheduler()` in a suite.
    ///
    /// It is also the cell that proves this battery never reached `BGTaskScheduler` at all: five
    /// serialized clause suites, and not one of them constructs the only two
    /// types that could have.
    ///
    /// Both needles are spelled split, because this file is inside the directory being scanned.
    @Test func theProductionConformersAreBuiltByNothingHere() throws {
        let tests = try MeshP7Acceptance.testTreeSources()
        #expect(tests.count >= 280, "the test-target scan lost its files")
        let schedulerCall = "SystemCompanionRefreshScheduler" + "("
        let handleCall = "SystemCompanionRefreshTaskHandle" + "("

        #expect(MeshP7Acceptance.homes(of: schedulerCall, in: tests).isEmpty, """
            a test now constructs the production scheduler. If that is deliberate, this honesty \
            row is obsolete and must be REWRITTEN rather than deleted — it would be claiming less \
            than the tree proves, which is the opposite failure and just as misleading
            """)
        #expect(MeshP7Acceptance.homes(of: handleCall, in: tests).isEmpty,
                "and nothing wraps a real `BGAppRefreshTask` either")

        let refresh = try MeshP7Acceptance.sources(under: MeshP10Acceptance.refreshRoot)
        #expect(MeshP7Acceptance.homes(of: "final class SystemCompanionRefreshScheduler", in: refresh).count == 1,
                "the untested remainder is still exactly one type…")
        #expect(MeshP7Acceptance.homes(of: "final class SystemCompanionRefreshTaskHandle", in: refresh).count == 1,
                "…beside exactly one more")
    }
}
