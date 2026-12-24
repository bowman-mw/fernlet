import Foundation

/// Who carries a guided run, and how another device asks it to move (the watch plan, owner-approved
/// 2026-10-21 and 2026-12-19).
///
/// One device carries a run and is the only one that commits its transitions; the other shows it and sends
/// requests. The iPhone alone issues the carrying: each grant has an epoch, higher than any before it, and
/// "Continue on iPhone" issues a higher one and fences every epoch before. Two copies are ordered by epoch,
/// then by the count of committed changes, never by a clock or by which device holds them.
///
/// Pure values and transitions like the run itself, shared by the app, the widgets and the watch. A run no
/// watch ever carried has no ``GuidedWorkoutRunState/authority`` and behaves as it always did.
extension GuidedWorkoutRunState {
    /// The frozen tokens of ``Authority/carrierRaw``. Persisted and sent between devices: never renamed.
    nonisolated enum CarrierToken {
        static let phone = "phone"
        static let watch = "watch"
    }

    /// The grant a run is carried under.
    struct Authority: Codable, Hashable {
        /// ``CarrierToken`` of the device that commits this run's changes.
        var carrierRaw: String
        /// The grant's number. Only the iPhone issues one, always above every one before it.
        var epoch: Int
        /// The highest epoch that no longer counts. A copy at or below it is never taken.
        var fencedThrough: Int?
        /// Which version of the plan the run was started from.
        var planRevision: Int
        /// Changes committed so far. Goes up by one with each, and never down.
        var seq: Int
        /// The latest requests already carried out, oldest first, so one delivered twice acts once.
        var appliedRequests: [UUID]?

        /// Request ids kept at most (R3). Far more than can be under way between two devices.
        static let maxAppliedRequests = 32

        init(carrierRaw: String, epoch: Int, planRevision: Int, fencedThrough: Int? = nil, seq: Int = 0) {
            self.carrierRaw = carrierRaw
            self.epoch = epoch
            self.planRevision = planRevision
            self.fencedThrough = fencedThrough
            self.seq = seq
        }

        /// Whether a copy under this grant replaces one under `other`: a fenced epoch never does, then the
        /// higher epoch, then the higher count of changes. Equal copies replace nothing.
        func supersedes(_ other: Authority) -> Bool {
            let fence = max(fencedThrough ?? 0, other.fencedThrough ?? 0)
            guard epoch > fence else { return false }
            if epoch != other.epoch { return epoch > other.epoch }
            return seq > other.seq
        }

        /// The grant after "Continue on iPhone": the next epoch, carried by the phone, with every epoch
        /// up to this one fenced.
        func takenBackByPhone() -> Authority {
            Authority(carrierRaw: CarrierToken.phone, epoch: epoch + 1, planRevision: planRevision,
                      fencedThrough: epoch, seq: seq + 1)
        }

        /// Notes that request `id` was carried out, keeping the latest ``maxAppliedRequests``.
        fileprivate mutating func note(_ id: UUID) {
            appliedRequests = Array(((appliedRequests ?? []) + [id]).suffix(Self.maxAppliedRequests))
        }
    }

    /// Whether the watch moves this run, so the iPhone only shows it and asks.
    var isCarriedByWatch: Bool { authority?.carrierRaw == CarrierToken.watch }

    /// What the device that does not carry the run asks of the one that does.
    struct Request: Codable, Hashable, Identifiable {
        /// Stays the same however often the request is sent.
        var id: UUID
        /// ``RequestToken``. One only a newer build knows is refused.
        var actionRaw: String
        /// The seconds of a rest change; nil for every other action.
        var seconds: Int?
        /// The run's ``Authority/seq`` as the asking device showed it.
        var seenSeq: Int
        /// The step a "Do this now" is for: the first step of that exercise, as the asking device showed it. Nil for
        /// every other action. Optional, so a request from an earlier build still opens.
        var stepID: UUID?
    }

    /// The frozen tokens of ``Request/actionRaw``. Sent between devices: never renamed.
    nonisolated enum RequestToken {
        static let setDone = "setDone"
        static let skipRest = "skipRest"
        static let adjustRest = "adjustRest"
        static let pause = "pause"
        static let resume = "resume"
        static let abandon = "abandon"
        /// "Skip to next exercise" (``GuidedWorkoutRunState/skipToNextExercise(now:)``).
        static let skipExercise = "skipExercise"
        /// "Do this now" on the exercise holding ``Request/stepID`` (``GuidedWorkoutRunState/doNow(stepAt:now:)``).
        static let doNow = "doNow"
        /// "Skip drop" (``GuidedWorkoutRunState/skipDrop(now:)``).
        static let skipDrop = "skipDrop"
    }

    /// What became of a ``Request``.
    enum RequestAnswer: Equatable {
        /// Carried out now.
        case applied
        /// Carried out before: the same request, delivered again.
        case repeated
        /// Not carried out: the run had moved on, or the action does not fit where it is.
        case refused
    }

    /// Makes `change` as one committed change: the run's count goes up by one when anything moved. A run
    /// with no grant just changes. Returns whether anything moved.
    mutating func commit(_ change: (inout GuidedWorkoutRunState) -> Void) -> Bool {
        var next = self
        change(&next)
        guard next != self else { return false }
        next.authority?.seq += 1
        self = next
        return true
    }

    /// Carries out a request from the other device, at most once.
    ///
    /// "Done set", "Skip rest", a rest change, skipping an exercise and "Do this now" act on what the person was
    /// looking at, so they are refused once the run has changed since. Pausing, resuming and ending mean the same at
    /// any set.
    mutating func carryOut(_ request: Request, now: Date) -> RequestAnswer {
        guard let grant = authority else { return .refused }
        if grant.appliedRequests?.contains(request.id) == true { return .repeated }
        let anySet = [RequestToken.pause, RequestToken.resume, RequestToken.abandon]
        guard anySet.contains(request.actionRaw) || request.seenSeq == grant.seq else { return .refused }
        let moved = commit { $0.perform(request, now: now) }
        guard moved else { return .refused }
        authority?.note(request.id)
        return .applied
    }

    /// The transition a request stands for; nothing for an action this build does not know.
    private mutating func perform(_ request: Request, now: Date) {
        switch request.actionRaw {
        case RequestToken.setDone: markSetDone(now: now)
        case RequestToken.skipRest: skipRest(now: now)
        case RequestToken.adjustRest:
            guard adjustRest(by: request.seconds ?? 0, now: now) else { return }
        case RequestToken.pause: pause(now: now)
        case RequestToken.resume: resume(now: now)
        case RequestToken.abandon: end(now: now)
        case RequestToken.skipExercise: skipToNextExercise(now: now)
        case RequestToken.skipDrop: skipDrop(now: now)
        case RequestToken.doNow:
            // Found again by its id: the list may have changed order since it was shown.
            guard let index = exercises.firstIndex(where: { $0.id == request.stepID }), doNow(stepAt: index, now: now) else { return }
        default: return
        }
    }
}
