// HouseholdCompanionSprite.swift
// Fernlet
//
// A person's companion in a household picture, row or tag.
//
// The person holding the device sees their own as the map draws it (owner, 2026-12-18): the day's colour and face, the pieces it
// wears, asleep at night, read from the store as it is drawn (`WorldCompanionLook.current`). Nobody else's day is known here, and
// none is ever sent: a housemate's is drawn in the look they share, well and awake. So this is a matter of drawing only; what goes
// to the household stays the look alone (`FernletStore+HouseholdLooks.swift`).
//
// The joining screens draw the person's own shared look instead (`HouseholdJoinCompanion`): there it stands for what the others see.

import FernletDomainModel
import SwiftUI

/// Somebody's companion in the household: the person's own as it is on the map, anybody else's in the look they share.
struct HouseholdCompanionSprite: View {
    /// The look to draw: a housemate's, and one's own where there is no store to read (a DEBUG test scene).
    private let look: WorldCompanionLook
    /// Whether it is the person holding this device.
    private let isMe: Bool
    /// Whether it breathes.
    private let isActive: Bool
    /// Points per sprite pixel.
    private let scale: CGFloat
    /// The store the root hands every screen and sheet to draw Sprout from.
    @Environment(\.worldPlateStore) private var store

    /// Somebody's companion; a `look` of `nil` draws Sprout's own.
    init(look: CompanionAppearance?, isMe: Bool, isActive: Bool = true, scale: CGFloat) {
        self.look = WorldCompanionLook(appearance: look ?? .standard, state: .thriving, asleep: false)
        (self.isMe, self.isActive, self.scale) = (isMe, isActive, scale)
    }

    /// The person's own companion, where a screen already has its look as drawn (the codes).
    init(own look: WorldCompanionLook, scale: CGFloat) {
        self.look = look
        (isMe, isActive, self.scale) = (true, true, scale)
    }

    var body: some View {
        if isMe, store != nil {
            // Each minute, for the night; the day's changes redraw it by themselves.
            TimelineView(.everyMinute) { timeline in sprite(at: timeline.date) }
        } else {
            sprite(at: .distantPast)
        }
    }

    private func sprite(at date: Date) -> some View {
        WorldCompanionSprite(now: Self.picture(look, isMe: isMe, store: store, at: date), isActive: isActive, pixelScale: scale)
    }

    /// The companion as it is drawn at `date`: the person's own as the map has it, anybody else's in `look`, well and awake.
    static func picture(_ look: WorldCompanionLook, isMe: Bool, store: FernletStore?, at date: Date) -> WorldCompanionNow {
        guard isMe, let store else { return WorldCompanionNow(state: .thriving, look: look, pose: WorldCompanionPose(), emotion: nil) }
        return WorldCompanionLook.current(store: store, at: date)
    }
}
