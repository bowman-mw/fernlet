// HouseholdCatchUpInbox.swift
// FernletSocial/Household
//
// What one connection of the household radio received and the desk has not been handed yet: in order, and
// never more than one catch-up can need (household step 3a).

import FernletHousehold
import Foundation

/// One connection's messages, in the order they came, for the one task that hands them to the desk.
@MainActor
final class HouseholdCatchUpInbox {
    /// Messages one connection may bring: the core's five kinds, of which rows come in at most 32 parts.
    nonisolated static let maxMessages = 48
    /// Bytes that may wait: everything one catch-up may bring, and one message more.
    nonisolated static let maxWaitingBytes = HouseholdTodayBounds.maxSwapBytes + 2 * HouseholdTodayBounds.maxMessageBytes

    /// The messages, for one reader.
    let messages: AsyncStream<Data>
    private let continuation: AsyncStream<Data>.Continuation
    private var taken = 0
    private var waitingBytes = 0

    /// An empty inbox.
    init() {
        (messages, continuation) = AsyncStream.makeStream(bufferingPolicy: .bufferingOldest(Self.maxMessages))
    }

    /// Adds a message. Returns `false`, and adds nothing, for more than one catch-up can bring.
    func put(_ message: Data) -> Bool {
        guard taken < Self.maxMessages, waitingBytes + message.count <= Self.maxWaitingBytes else { return false }
        taken += 1
        waitingBytes += message.count
        continuation.yield(message)
        return true
    }

    /// Says that the reader has `message`.
    func handedOver(_ message: Data) { waitingBytes -= message.count }

    /// Nothing more will come.
    func close() { continuation.finish() }
}
