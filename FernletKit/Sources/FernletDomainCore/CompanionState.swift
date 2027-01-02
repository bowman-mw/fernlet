/// The five-way daily wellbeing state the companion renders (thriving … sick).
///
/// Derived from the daily score by the scoring layer and persisted on `DailyHealthScore`. It
/// never crosses the friend wire directly: `FernletDomainModel`'s `fuzzy` fold collapses it to the
/// 3-way `FriendFuzzyState` first, so friends see vibes, never the granular state.
///
/// The raw value is FROZEN, and more firmly than most. Besides persisting on `DailyHealthScore`, it
/// is byte-mirrored by `WidgetCompanionState` in the widget extension, which reads the raw string
/// out of the shared app-group snapshot and re-parses it in a SEPARATE PROCESS. Translating it would
/// make every widget fail that parse and render its no-state fallback, with nothing in the app to
/// show why. It is also a field of the Coach export schema, which a second app has to read.
///
/// The word a person reads is `displayName`, which `FernletDomainModel` adds beside its string
/// catalog. This module carries the token alone, so a target that only parses the state (the Apple
/// Watch widgets) links a few hundred bytes and not the whole domain model.
public nonisolated enum CompanionState: String, Codable, Sendable {
    case thriving = "Thriving"
    case okay = "Okay"
    case tired = "Tired"
    case resting = "Resting"
    case sick = "Sick"
}
