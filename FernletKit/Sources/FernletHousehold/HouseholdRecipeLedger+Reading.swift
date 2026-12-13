// HouseholdRecipeLedger+Reading.swift
// FernletHousehold
//
// Reading the ledger back (household step 2d). TOLERANT: a later Fernlet may add a key or a kind, and an older one may have
// left one out. What this build does not know is passed over, what is missing is as if nothing had been noted, and one entry
// that can't be read is left out alone: the acts that wait here exist nowhere else, so nothing may make the whole unreadable.

import Foundation

/// A value that may not read: `nil` then, and the rest is read all the same.
nonisolated struct HouseholdLenient<Value: Decodable>: Decodable {
    let value: Value?

    init(from decoder: Decoder) {
        value = try? Value(from: decoder)
    }
}

nonisolated extension KeyedDecodingContainer {
    /// The value of `key`, or `fallback` when it is missing or can't be read.
    func value<Value: Decodable>(_ key: Key, or fallback: Value) -> Value {
        (try? decodeIfPresent(Value.self, forKey: key)) ?? fallback
    }

    /// The value of `key`, or `nil`.
    func optional<Value: Decodable>(_ key: Key) -> Value? {
        (try? decodeIfPresent(Value.self, forKey: key)) ?? nil
    }

    /// The entries of `key` that read, each by itself.
    func entries<Value: Decodable>(_ key: Key) -> [String: Value] {
        value(key, or: [String: HouseholdLenient<Value>]()).compactMapValues(\.value)
    }
}

extension HouseholdRecipeLedger {
    /// Reads a ledger back (see the head of this file).
    public init(from decoder: Decoder) throws {
        self.init()
        let container = try decoder.container(keyedBy: CodingKeys.self)
        household = try container.decode(String.self, forKey: .household)
        waiting = container.entries(.waiting)
        carried = container.entries(.carried)
        agreed = container.entries(.agreed)
        takenOutAs = container.entries(.takenOutAs)
        oldTexts = container.entries(.oldTexts)
        arrived = container.entries(.arrived)
        onceHeld = container.value(.onceHeld, or: [])
        missingSince = container.entries(.missingSince)
        links = container.entries(.links)
        firstAuthors = container.entries(.firstAuthors)
        copiesBegunAt = container.optional(.copiesBegunAt)
        copiesMadeAt = container.optional(.copiesMadeAt)
        lookedAt = container.optional(.lookedAt)
        cameIn = container.value(.cameIn, or: [])
    }
}

extension HouseholdWaitingActs {
    /// Reads acts back: one kind that can't be read takes none of the others with it.
    public init(from decoder: Decoder) throws {
        self.init()
        let container = try decoder.container(keyedBy: CodingKeys.self)
        text = container.optional(.text)
        photo = container.optional(.photo)
        sharing = container.optional(.sharing)
        link = container.optional(.link)
        bookID = container.optional(.bookID)
    }
}

extension HouseholdTextAct {
    /// Reads an act back: without its words or its time it is none.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(at: try container.decode(Date.self, forKey: .at), startedFrom: container.optional(.startedFrom),
                  words: try container.decode(String.self, forKey: .words), base: container.optional(.base))
        times = container.entries(.times)
        said = container.value(.said, or: [])
        between = container.value(.between, or: [])
    }
}
