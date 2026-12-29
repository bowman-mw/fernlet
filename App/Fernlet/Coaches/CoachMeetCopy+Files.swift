import FernletUI
import Foundation

/// The words about a coach's videos, and about the copy with the clips of the person.
extension CoachMeetCopy {
    // MARK: Videos

    static func videos(_ count: Int) -> String {
        String(localized: "coachMeet.files.videos", defaultValue: "\(count) videos", comment: "A row in a hand-over: a coach's own videos of exercises. Needs a plural variation.")
    }

    static func videosFrom(_ count: Int, _ coach: String) -> String {
        String(localized: "coachMeet.files.videosFrom", defaultValue: "\(count) videos from \(coach)",
               comment: "A row: videos the phone has no room for. Arguments: how many, then the coach's first name. Needs a plural variation.")
    }

    static func video(of exercise: String) -> String {
        String(localized: "coachMeet.files.video", defaultValue: "\(exercise) video", comment: "A row: a coach's own video of one exercise. Argument: the exercise's name, 'Goblet squat'.")
    }

    /// "14 of 21 MB". What is here is rounded down, so that it is all here only when it is.
    static func amount(_ here: Int, of all: Int) -> String {
        let whole = (here >= all ? all + megabyte - 1 : here) / megabyte
        return String(localized: "coachMeet.files.amount", defaultValue: "\(whole.formatted()) of \(size(all))",
               comment: "How much of a coach's videos has come over. Arguments: a number of megabytes, then the whole with its unit: '14', '21 MB'.")
    }

    /// Whole megabytes, rounded up: "21 MB".
    static func size(_ bytes: Int) -> String {
        Int64((bytes + megabyte - 1) / megabyte * megabyte).formatted(.byteCount(style: .file, allowedUnits: .mb))
    }

    private static let megabyte = 1_000_000

    static var carryOn: String {
        String(localized: "coachMeet.files.carryOn", defaultValue: "If you lose each other, the videos carry on from here next time.",
               comment: "Under what is coming over from the coach's device. The person and the coach, whose devices may lose the connection.")
    }

    static var saved: String { String(localized: "Saved") }

    static var halfHere: String {
        String(localized: "coachMeet.files.half", defaultValue: "Half of it is here. It carries on next time", comment: "Under a video that was cut off about half way. No full stop at the end.")
    }

    /// - Parameter amount: ``amount(_:of:)``.
    static func partHere(_ amount: String) -> String {
        String(localized: "coachMeet.files.part", defaultValue: "\(amount). It carries on next time",
               comment: "Under a video that was cut off. Argument: '14 of 21 MB'. No full stop at the end.")
    }

    static var carriesOn: String {
        String(localized: "coachMeet.files.carriesOn", defaultValue: "It carries on next time", comment: "Under a copy whose clips haven't all come over. No full stop at the end.")
    }

    static func ownVersion(of exercise: String) -> String {
        String(localized: "coachMeet.files.ownVersion", defaultValue: "Until it comes over, you’ll see Fernlet’s own version of the \(exercise).",
               comment: "Under a coach's video that was cut off. Argument: the exercise's name in the middle of a sentence, 'glute bridge'.")
    }

    // MARK: No room

    static func noRoom(_ count: Int) -> String {
        String(localized: "coachMeet.noRoom.title", defaultValue: "Not enough room for \(count) videos", comment: "Heading: the iPhone is too full for a coach's videos. Needs a plural variation.")
    }

    /// The number isn't in the sentence, so a plural variation can't choose it.
    static func noRoomSentence(_ size: String, isOne: Bool) -> String {
        isOne
            ? String(localized: "coachMeet.noRoom.sentence.one", defaultValue: "It needs \(size), and this iPhone is almost full.",
                     comment: "Under 'Not enough room for 1 video'. Argument: '12 MB'.")
            : String(localized: "coachMeet.noRoom.sentence", defaultValue: "They need \(size), and this iPhone is almost full.",
                     comment: "Under 'Not enough room for 2 videos'. Argument: '21 MB'.")
    }

    static var waitingForRoom: String {
        String(localized: "coachMeet.noRoom.waiting", defaultValue: "Waiting for room", comment: "Under a coach's videos, or a copy, that the iPhone has no room for")
    }

    static func freeUpThenAgain(_ coach: String, isOne: Bool) -> String {
        isOne
            ? String(localized: "coachMeet.noRoom.note.one", defaultValue: "Free up some space, then try again while you’re with \(coach). Or get it next time you meet.",
                     comment: "What to do when one of a coach's videos doesn't fit. Argument: the coach's first name.")
            : String(localized: "coachMeet.noRoom.note", defaultValue: "Free up some space, then try again while you’re with \(coach). Or get them next time you meet.",
                     comment: "What to do when a coach's videos don't fit. Argument: the coach's first name.")
    }

    // MARK: A copy

    static func copy(of day: Date) -> String {
        String(localized: "coachMeet.copy.title", defaultValue: "Your copy of \(CoachLinkCopy.day(day))",
               comment: "A row: what the coach gave the person of their session. Argument: a day such as 'Fri 11 Dec'.")
    }

    static var copiesFromSessions: String {
        String(localized: "coachMeet.copy.heading", defaultValue: "Copies from sessions", comment: "What a coach gave the person of their sessions: the clips of them, what to work on and measurements")
    }

    static func clips(_ count: Int) -> String {
        String(localized: "coachMeet.copy.clips", defaultValue: "\(count) clips", comment: "In 'Your copy': short films of the person. Needs a plural variation.")
    }

    static var whatToWorkOn: String {
        String(localized: "coachMeet.copy.workOn", defaultValue: "what to work on", comment: "In a list of what is in 'Your copy': '3 clips, what to work on, 5 measurements'")
    }

    static func measurements(_ count: Int) -> String {
        String(localized: "coachMeet.copy.measurements", defaultValue: "\(count) measurements", comment: "In 'Your copy'. Needs a plural variation.")
    }

    static func whereCopyIs(_ coach: String) -> String {
        String(localized: "coachMeet.copy.where", defaultValue: "The copy is on \(coach)’s page, under Copies from sessions.",
               comment: "Under what arrived. Argument: the coach's first name. 'Copies from sessions' is a row on the coach's page.")
    }

    static var seeCopy: String {
        String(localized: "coachMeet.copy.see", defaultValue: "See the copy", comment: "Button: opens what the coach gave the person of their session")
    }
}
