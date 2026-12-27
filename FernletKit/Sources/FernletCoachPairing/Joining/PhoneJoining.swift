import Foundation

/// A trainee as the coach already has them: who, the coach's name for them, and the key of their phone, if one is paired.
public struct KnownTrainee: Equatable, Sendable {
    public let id: UUID, name: String, phoneKey: Data?

    public init(id: UUID, name: String, phoneKey: Data?) { (self.id, self.name, self.phoneKey) = (id, name, phoneKey) }
}

/// The coach's yes to "Join these two?": the trainee they picked, and both names as the sheet showed them.
public struct JoinConfirmation: Equatable, Sendable {
    public let trainee: UUID, traineeName: String, phoneName: ShownName

    public init(trainee: UUID, traineeName: String, phoneName: ShownName) {
        (self.trainee, self.traineeName, self.phoneName) = (trainee, traineeName, phoneName)
    }
}

/// Which trainee a phone belongs to now. The id is the one everything about the trainee is kept under, so all of it stays.
public struct JoinedPhone: Equatable, Sendable {
    public let trainee: UUID
    public let phone: PairedPhone
}

/// Why a phone wasn't joined to a trainee. Nothing changed.
public enum JoinFailure: Error, Equatable, Sendable {
    /// The trainee was removed meanwhile, or was never here.
    case noSuchTrainee
    case traineeHasAPhone
    /// This phone is paired with the trainee with this id.
    case phoneIsTaken(by: UUID)
    /// The sheet showed other names than the ones that count now.
    case notWhatWasShown
}

/// "Who is this?" after a pairing: putting the phone with a trainee the coach already has, or with someone new.
///
/// Nothing here compares a phone's name with a trainee's, or says that one looks right. The coach picks.
public enum PhoneJoining {
    /// The trainees with no phone, in the order they came in. There is no first choice among them.
    public static func choices(among trainees: [KnownTrainee]) -> [KnownTrainee] { trainees.filter { $0.phoneKey == nil } }

    /// - Parameter trainees: All of them as they are now, those with a phone too: a phone may have been paired on another device
    ///   while the sheet was open. **Those whose details can't be opened here must be in it as well**, with their phone's key and any name: left
    ///   out, their phone would look free and could be given to someone else.
    public static func join(_ phone: PairedPhone, confirmed: JoinConfirmation, among trainees: [KnownTrainee]) throws(JoinFailure) -> JoinedPhone {
        try checkIsFree(phone, among: trainees)
        let picked = trainees.filter { $0.id == confirmed.trainee }
        guard let trainee = picked.first else { throw .noSuchTrainee }
        guard picked.allSatisfy({ $0.phoneKey == nil }) else { throw .traineeHasAPhone }
        guard Data(trainee.name.utf8) == Data(confirmed.traineeName.utf8), phone.name == confirmed.phoneName else { throw .notWhatWasShown }
        return JoinedPhone(trainee: trainee.id, phone: phone)
    }

    /// "Someone new", under an id of their own.
    ///
    /// - Parameter trainees: All of them, as for ``join(_:confirmed:among:)``.
    public static func addSomeoneNew(_ phone: PairedPhone, among trainees: [KnownTrainee]) throws(JoinFailure) -> JoinedPhone {
        try checkIsFree(phone, among: trainees)
        return JoinedPhone(trainee: UUID(), phone: phone)
    }

    private static func checkIsFree(_ phone: PairedPhone, among trainees: [KnownTrainee]) throws(JoinFailure) {
        if let owner = trainees.first(where: { $0.phoneKey == phone.key }) { throw .phoneIsTaken(by: owner.id) }
    }
}
