/// Something with a name, a number, a code or an id in it. Printed, dumped or logged by accident, it doesn't show any of them.
nonisolated protocol CoachUnprinted: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {}

nonisolated extension CoachUnprinted {
    var description: String { "(not shown)" }
    var debugDescription: String { description }
    var customMirror: Mirror { Mirror(self, children: EmptyCollection<Mirror.Child>()) }
}

extension CoachListing: CoachUnprinted {}
extension CoachRecord: CoachUnprinted {}
extension CoachLinkGiver: CoachUnprinted {}
