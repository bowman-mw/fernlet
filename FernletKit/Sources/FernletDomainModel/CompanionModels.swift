// CompanionModels.swift
// Split out of Models.swift (SPM carve-up §5c). Companion appearance, workshop, and texture models.

import Foundation
import FernletFoundation

/// The developer-notes "workshop" content shown behind the `showDeveloperNotes` setting.
///
/// Three ``TextureEntry`` lists (texture observations, handoff notes, Claude notes) persisted in the
/// synced snapshot; the decode path re-seeds the default starter entries when a list is absent so
/// legacy blobs keep their seeded content.
public nonisolated struct WorkshopData: Codable, Equatable {
    public var textureEntries: [TextureEntry] = []
    public var handoffEntries: [TextureEntry] = [
        TextureEntry(title: "Native handoff", body: "Core logging flows are now modeled as SwiftUI screens with local persistence.", tags: [.delight])
    ]
    public var claudeNotesEntries: [TextureEntry] = [
        TextureEntry(title: "AI behavior", body: "External web AI calls are represented with deterministic local suggestions until an iOS API layer is added.", tags: [.tension])
    ]

    nonisolated public init() {}

    public init(textureEntries: [TextureEntry], handoffEntries: [TextureEntry], claudeNotesEntries: [TextureEntry]) {
        self.textureEntries = textureEntries
        self.handoffEntries = handoffEntries
        self.claudeNotesEntries = claudeNotesEntries
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        textureEntries = try c.decodeIfPresent([TextureEntry].self, forKey: .textureEntries) ?? []
        handoffEntries = try c.decodeIfPresent([TextureEntry].self, forKey: .handoffEntries) ?? [
            TextureEntry(title: "Native handoff", body: "Core logging flows are now modeled as SwiftUI screens with local persistence.", tags: [.delight])
        ]
        claudeNotesEntries = try c.decodeIfPresent([TextureEntry].self, forKey: .claudeNotesEntries) ?? [
            TextureEntry(title: "AI behavior", body: "External web AI calls are represented with deterministic local suggestions until an iOS API caller is added.", tags: [.tension])
        ]
    }
}

/// One dated observation entry in ``WorkshopData``.
///
/// `tags` decodes tolerantly — unknown tokens park in `unknownTagTokens` and are re-encoded
/// (``EnumDecodeCompat``) — so a tag minted by a newer build can't brick the synced blob's
/// `workshop` field on an older device.
public nonisolated struct TextureEntry: Identifiable, Codable, Equatable {
    public var id = UUID()
    public var title: String = FernletDate.shortDate(for: .now) + " observation"
    public var body: String
    public var tags: Set<TextureTag>
    /// Unknown `tags` tokens from a newer build, parked instead of thrown on (a throw in the
    /// blob's `workshop` bricks the store) and re-encoded so a save here can't strip them
    /// (`EnumDecodeCompat`).
    public var unknownTagTokens: [String] = []
    public var createdAt = Date()

    public init(id: UUID = UUID(), title: String = FernletDate.shortDate(for: .now) + " observation", body: String, tags: Set<TextureTag> = [], createdAt: Date = Date()) {
        self.id = id; self.title = title; self.body = body; self.tags = tags; self.createdAt = createdAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? (FernletDate.shortDate(for: .now) + " observation")
        body = try c.decode(String.self, forKey: .body)
        let tagSplit = try c.decodeTolerantEnumSet(
            TextureTag.self, forKey: .tags, parkedTokensKey: .unknownTagTokens)
        tags = tagSplit.known
        unknownTagTokens = tagSplit.unknownTokens
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
    }
}

/// The valence tag on a ``TextureEntry`` (tension, delight, friction).
///
/// Raw-string `Codable`; tokens from newer builds are parked by ``TextureEntry``'s tolerant set
/// decode rather than thrown on.
public nonisolated enum TextureTag: String, Codable, CaseIterable, Identifiable {
    case tension, delight, friction
    public var id: String { rawValue }
}

/// The companion's full cosmetic configuration: body style, palette, accessory, clothing, side item,
/// and their colors.
///
/// Lives in ``FernletSettings`` (the synced blob) and also crosses the friend wire inside
/// ``FriendStatePayload``, so every enum field decodes tolerantly with a parked-token side channel
/// (``EnumDecodeCompat``): a cosmetic case minted by a newer build freezes to the default here, is
/// preserved through re-saves, and is re-adopted after upgrade; an explicit local edit clears the
/// park via `didSet`. The `*CustomColorHex` strings are the only free-text surface and are clamped
/// at the wire boundary by ``FriendStatePayload``'s `sanitizedAppearance`.
public nonisolated struct CompanionAppearance: Codable, Equatable, Sendable {
    // Every enum field decodes tolerantly (freeze-on-unknown + parked-token side channel): these
    // are the closet/customization enums, exactly the surface a newer build extends with new
    // cosmetics, and a present-but-unknown raw value in the synced settings blob would otherwise
    // throw and brick the older device into read-only recovery. The parked token is re-encoded
    // (so a save here can't clobber the newer device's choice), re-adopted by a build that knows
    // it, and cleared on an explicit local edit via `didSet` (`EnumDecodeCompat`). The wardrobe
    // bindings write through `WritableKeyPath` subscripts, which go through the property setters,
    // so the observers fire on every user edit.
    public var bodyStyle: CompanionBodyStyle = .circle {
        didSet { unknownBodyStyleToken = nil }
    }
    public var unknownBodyStyleToken: String? = nil
    public var palette: CompanionPalette = .state {
        didSet { unknownPaletteToken = nil }
    }
    public var unknownPaletteToken: String? = nil
    public var bodyColor: CompanionAssetColor = .state {
        didSet { unknownBodyColorToken = nil }
    }
    public var unknownBodyColorToken: String? = nil
    public var bodyCustomColorHex: String?
    public var accessory: CompanionAccessory = .sprout {
        didSet { unknownAccessoryToken = nil }
    }
    public var unknownAccessoryToken: String? = nil
    public var accessoryColor: CompanionAssetColor = .fern {
        didSet { unknownAccessoryColorToken = nil }
    }
    public var unknownAccessoryColorToken: String? = nil
    public var accessoryCustomColorHex: String?
    /// What the companion wears on its face, apart from the head piece: the sprout leaf or flower
    /// (``accessory``) no longer replaces glasses. It has its own colour (``faceAccessoryColor``). A blob
    /// written before it, with `accessory` on glasses, decodes as glasses on the face, no head piece, and
    /// the accessory's colour carried over.
    public var faceAccessory: CompanionFaceAccessory = .none {
        didSet { unknownFaceAccessoryToken = nil }
    }
    public var unknownFaceAccessoryToken: String? = nil
    public var faceAccessoryColor: CompanionAssetColor = .fern {
        didSet { unknownFaceAccessoryColorToken = nil }
    }
    public var unknownFaceAccessoryColorToken: String? = nil
    public var faceAccessoryCustomColorHex: String?
    public var clothing: CompanionClothing = .none {
        didSet { unknownClothingToken = nil }
    }
    public var unknownClothingToken: String? = nil
    public var clothingColor: CompanionAssetColor = .terracotta {
        didSet { unknownClothingColorToken = nil }
    }
    public var unknownClothingColorToken: String? = nil
    public var clothingCustomColorHex: String?
    public var sideItem: CompanionSideItem = .none {
        didSet { unknownSideItemToken = nil }
    }
    public var unknownSideItemToken: String? = nil
    public var sideItemColor: CompanionAssetColor = .bark {
        didSet { unknownSideItemColorToken = nil }
    }
    public var unknownSideItemColorToken: String? = nil
    public var sideItemCustomColorHex: String?
    // G8 (owner's picks, 2026-11-15): hair, eyes, pattern and background. Each defaults to today's
    // look, so an appearance saved before them paints pixel for pixel as it did.
    public var hairStyle: CompanionHairStyle = .none {
        didSet { unknownHairStyleToken = nil }
    }
    public var unknownHairStyleToken: String? = nil
    /// The hair's colour as `#RRGGBB` (a suggested swatch or the person's own); nil wears the default
    /// brown. Free text like the other `*CustomColorHex` strings, so it is clamped at the wire.
    public var hairColorHex: String?
    public var eyeStyle: CompanionEyes = .round {
        didSet { unknownEyeStyleToken = nil }
    }
    public var unknownEyeStyleToken: String? = nil
    /// The eyes' colour as `#RRGGBB`; nil is the face's ink. Only Big and Button eyes show it.
    public var eyeColorHex: String?
    public var pattern: CompanionPattern = .plain {
        didSet { unknownPatternToken = nil }
    }
    public var unknownPatternToken: String? = nil
    /// The scene behind the companion off the map. Never sent to friends (owner, 2026-11-15).
    public var background: CompanionBackground = .none {
        didSet { unknownBackgroundToken = nil }
    }
    public var unknownBackgroundToken: String? = nil

    /// The immutable default appearance. `CompanionAppearance` and its cosmetic enums are
    /// `Sendable` value types, so this constant is concurrency-safe by construction.
    public static let standard = CompanionAppearance()

    public init(
        bodyStyle: CompanionBodyStyle = .circle,
        palette: CompanionPalette = .state,
        bodyColor: CompanionAssetColor = .state,
        bodyCustomColorHex: String? = nil,
        accessory: CompanionAccessory = .sprout,
        accessoryColor: CompanionAssetColor = .fern,
        accessoryCustomColorHex: String? = nil,
        faceAccessory: CompanionFaceAccessory = .none,
        faceAccessoryColor: CompanionAssetColor = .fern,
        faceAccessoryCustomColorHex: String? = nil,
        clothing: CompanionClothing = .none,
        clothingColor: CompanionAssetColor = .terracotta,
        clothingCustomColorHex: String? = nil,
        sideItem: CompanionSideItem = .none,
        sideItemColor: CompanionAssetColor = .bark,
        sideItemCustomColorHex: String? = nil,
        hairStyle: CompanionHairStyle = .none,
        hairColorHex: String? = nil,
        eyeStyle: CompanionEyes = .round,
        eyeColorHex: String? = nil,
        pattern: CompanionPattern = .plain,
        background: CompanionBackground = .none
    ) {
        self.bodyStyle = bodyStyle
        self.palette = palette
        self.bodyColor = bodyColor
        self.bodyCustomColorHex = bodyCustomColorHex
        self.accessory = accessory
        self.accessoryColor = accessoryColor
        self.accessoryCustomColorHex = accessoryCustomColorHex
        self.faceAccessory = faceAccessory
        self.faceAccessoryColor = faceAccessoryColor
        self.faceAccessoryCustomColorHex = faceAccessoryCustomColorHex
        self.clothing = clothing
        self.clothingColor = clothingColor
        self.clothingCustomColorHex = clothingCustomColorHex
        self.sideItem = sideItem
        self.sideItemColor = sideItemColor
        self.sideItemCustomColorHex = sideItemCustomColorHex
        self.hairStyle = hairStyle
        self.hairColorHex = hairColorHex
        self.eyeStyle = eyeStyle
        self.eyeColorHex = eyeColorHex
        self.pattern = pattern
        self.background = background
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let bodyStyleSplit = try container.decodeTolerantEnum(
            CompanionBodyStyle.self, forKey: .bodyStyle, parkedTokenKey: .unknownBodyStyleToken, default: .circle)
        bodyStyle = bodyStyleSplit.value
        unknownBodyStyleToken = bodyStyleSplit.parkedToken
        let paletteSplit = try container.decodeTolerantEnum(
            CompanionPalette.self, forKey: .palette, parkedTokenKey: .unknownPaletteToken, default: .state)
        palette = paletteSplit.value
        unknownPaletteToken = paletteSplit.parkedToken
        let bodyColorSplit = try container.decodeTolerantEnum(
            CompanionAssetColor.self, forKey: .bodyColor, parkedTokenKey: .unknownBodyColorToken,
            default: CompanionAssetColor(palette: palette))
        bodyColor = bodyColorSplit.value
        unknownBodyColorToken = bodyColorSplit.parkedToken
        bodyCustomColorHex = try container.decodeIfPresent(String.self, forKey: .bodyCustomColorHex)
        let accessorySplit = try container.decodeTolerantEnum(
            CompanionAccessory.self, forKey: .accessory, parkedTokenKey: .unknownAccessoryToken, default: .sprout)
        accessory = accessorySplit.value
        unknownAccessoryToken = accessorySplit.parkedToken
        let accessoryColorSplit = try container.decodeTolerantEnum(
            CompanionAssetColor.self, forKey: .accessoryColor, parkedTokenKey: .unknownAccessoryColorToken, default: .fern)
        accessoryColor = accessoryColorSplit.value
        unknownAccessoryColorToken = accessoryColorSplit.parkedToken
        accessoryCustomColorHex = try container.decodeIfPresent(String.self, forKey: .accessoryCustomColorHex)
        // Glasses used to be one of the head accessory's choices; they are their own switch now.
        let faceSplit = try container.decodeTolerantEnum(
            CompanionFaceAccessory.self, forKey: .faceAccessory, parkedTokenKey: .unknownFaceAccessoryToken, default: .none)
        faceAccessory = faceSplit.value
        unknownFaceAccessoryToken = faceSplit.parkedToken
        let faceColorSplit = try container.decodeTolerantEnum(
            CompanionAssetColor.self, forKey: .faceAccessoryColor, parkedTokenKey: .unknownFaceAccessoryColorToken, default: .fern)
        faceAccessoryColor = faceColorSplit.value
        unknownFaceAccessoryColorToken = faceColorSplit.parkedToken
        faceAccessoryCustomColorHex = try container.decodeIfPresent(String.self, forKey: .faceAccessoryCustomColorHex)
        if accessory == .glasses {
            // The old glasses were coloured by the accessory slot: carry that colour to the face slot.
            accessory = .none
            faceAccessory = .glasses
            faceAccessoryColor = accessoryColor
            faceAccessoryCustomColorHex = accessoryCustomColorHex
        }
        let clothingSplit = try container.decodeTolerantEnum(
            CompanionClothing.self, forKey: .clothing, parkedTokenKey: .unknownClothingToken, default: .none)
        clothing = clothingSplit.value
        unknownClothingToken = clothingSplit.parkedToken
        let clothingColorSplit = try container.decodeTolerantEnum(
            CompanionAssetColor.self, forKey: .clothingColor, parkedTokenKey: .unknownClothingColorToken, default: .terracotta)
        clothingColor = clothingColorSplit.value
        unknownClothingColorToken = clothingColorSplit.parkedToken
        clothingCustomColorHex = try container.decodeIfPresent(String.self, forKey: .clothingCustomColorHex)
        let sideItemSplit = try container.decodeTolerantEnum(
            CompanionSideItem.self, forKey: .sideItem, parkedTokenKey: .unknownSideItemToken, default: .none)
        sideItem = sideItemSplit.value
        unknownSideItemToken = sideItemSplit.parkedToken
        let sideItemColorSplit = try container.decodeTolerantEnum(
            CompanionAssetColor.self, forKey: .sideItemColor, parkedTokenKey: .unknownSideItemColorToken, default: .bark)
        sideItemColor = sideItemColorSplit.value
        unknownSideItemColorToken = sideItemColorSplit.parkedToken
        sideItemCustomColorHex = try container.decodeIfPresent(String.self, forKey: .sideItemCustomColorHex)
        try decodeLooks(from: decoder)
    }

    /// The G8 slots (hair, eyes, pattern, background), each tolerant like the closet enums above.
    private mutating func decodeLooks(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let hair = try container.decodeTolerantEnum(
            CompanionHairStyle.self, forKey: .hairStyle, parkedTokenKey: .unknownHairStyleToken, default: .none)
        hairStyle = hair.value
        unknownHairStyleToken = hair.parkedToken
        hairColorHex = try container.decodeIfPresent(String.self, forKey: .hairColorHex)
        let eyes = try container.decodeTolerantEnum(
            CompanionEyes.self, forKey: .eyeStyle, parkedTokenKey: .unknownEyeStyleToken, default: .round)
        eyeStyle = eyes.value
        unknownEyeStyleToken = eyes.parkedToken
        eyeColorHex = try container.decodeIfPresent(String.self, forKey: .eyeColorHex)
        let pattern = try container.decodeTolerantEnum(
            CompanionPattern.self, forKey: .pattern, parkedTokenKey: .unknownPatternToken, default: .plain)
        self.pattern = pattern.value
        unknownPatternToken = pattern.parkedToken
        let background = try container.decodeTolerantEnum(
            CompanionBackground.self, forKey: .background, parkedTokenKey: .unknownBackgroundToken, default: .none)
        self.background = background.value
        unknownBackgroundToken = background.parkedToken
    }

    /// The appearance a friend receives: everything but the background, which stays on this phone.
    public var forFriends: CompanionAppearance {
        var copy = self
        copy.background = .none
        copy.unknownBackgroundToken = nil
        return copy
    }
}

/// The companion's body silhouette (circle, soft blob, pear, puddle).
///
/// One of the closet enums ``CompanionAppearance`` decodes tolerantly, so a style added by a newer
/// build never bricks an older paired device.
public nonisolated enum CompanionBodyStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case circle
    case softBlob
    case pear
    case puddle

    public var id: String { rawValue }

    /// The shape's name in the wardrobe's picker and on its equipped-item row.
    ///
    /// Localized in place (Spanish round, 2026-10-20): every reader draws it, and none compares it.
    /// `rawValue` is the frozen token the synced appearance and the friend wire carry.
    public var label: String {
        switch self {
        case .circle: String(localized: "companionBodyStyle.circle", defaultValue: "Circle", bundle: .module,
                             comment: "Wardrobe: companion body shape, a round circle")
        case .softBlob: String(localized: "companionBodyStyle.softBlob", defaultValue: "Soft", bundle: .module,
                               comment: "Wardrobe: companion body shape, a soft rounded blob")
        case .pear: String(localized: "companionBodyStyle.pear", defaultValue: "Pear", bundle: .module,
                           comment: "Wardrobe: companion body shape, pear-shaped")
        case .puddle: String(localized: "companionBodyStyle.puddle", defaultValue: "Puddle", bundle: .module,
                             comment: "Wardrobe: companion body shape, low and spread out like a puddle")
        }
    }
}

/// The companion's overall color palette; `.state` means "colored by today's mood".
///
/// Seeds the default ``CompanionAssetColor`` per slot (see its `init(palette:)`); decoded tolerantly
/// by ``CompanionAppearance``.
public nonisolated enum CompanionPalette: String, Codable, CaseIterable, Identifiable, Sendable {
    case state
    case fern
    case rose
    case sun
    case slate

    public var id: String { rawValue }

    /// The palette's name. Localized in place (Spanish round, 2026-10-20); `rawValue` is the
    /// frozen token.
    public var label: String {
        switch self {
        case .state: String(localized: "companionPalette.state", defaultValue: "Mood", bundle: .module,
                            comment: "Companion palette that follows the day's mood instead of a fixed colour")
        case .fern: String(localized: "companionPalette.fern", defaultValue: "Fern", bundle: .module,
                           comment: "Companion palette: light green")
        case .rose: String(localized: "companionPalette.rose", defaultValue: "Rose", bundle: .module,
                           comment: "Companion palette: pink")
        case .sun: String(localized: "companionPalette.sun", defaultValue: "Sun", bundle: .module,
                          comment: "Companion palette: yellow")
        case .slate: String(localized: "companionPalette.slate", defaultValue: "Slate", bundle: .module,
                            comment: "Companion palette: blue-grey")
        }
    }
}

/// A per-slot asset color; `.state` defers to the mood-derived palette at render time.
///
/// Used independently for body, accessory, clothing, and side item so each can be tinted
/// separately; decoded tolerantly by ``CompanionAppearance``. Actual color values live in the UI
/// layer (`ModelColors` in FernletUI) — this module holds only the token.
public nonisolated enum CompanionAssetColor: String, Codable, CaseIterable, Identifiable, Sendable {
    case state
    case moss
    case fern
    case rose
    case sun
    case slate
    case terracotta
    case cream
    case bark

    public var id: String { rawValue }

    /// The colour's reader-facing name — drawn under the swatch and spoken by VoiceOver.
    ///
    /// Localized (review T2-1). `rawValue` above is the FROZEN persisted token; this is the display
    /// half, and it was the one member of this file's four display forks that the localization
    /// round missed — ``CompanionState/displayName``, ``FeelingTag/label(addressing:)`` and
    /// ``SleepQuality/label`` all already resolve the same way.
    public var label: String {
        switch self {
        case .state: String(localized: "companionColor.state", defaultValue: "Mood", bundle: .module,
                            comment: "Companion colour option that follows the day's mood instead of a fixed colour")
        case .moss: String(localized: "companionColor.moss", defaultValue: "Moss", bundle: .module,
                           comment: "Companion colour: the app's green")
        case .fern: String(localized: "companionColor.fern", defaultValue: "Fern", bundle: .module,
                           comment: "Companion colour: a lighter green")
        case .rose: String(localized: "companionColor.rose", defaultValue: "Rose", bundle: .module,
                           comment: "Companion colour: pink")
        case .sun: String(localized: "companionColor.sun", defaultValue: "Sun", bundle: .module,
                          comment: "Companion colour: yellow")
        case .slate: String(localized: "companionColor.slate", defaultValue: "Slate", bundle: .module,
                            comment: "Companion colour: blue-grey")
        case .terracotta: String(localized: "companionColor.terracotta", defaultValue: "Clay", bundle: .module,
                                 comment: "Companion colour: the app's warm orange-red")
        case .cream: String(localized: "companionColor.cream", defaultValue: "Cream", bundle: .module,
                            comment: "Companion colour: off-white")
        case .bark: String(localized: "companionColor.bark", defaultValue: "Bark", bundle: .module,
                           comment: "Companion colour: dark brown")
        }
    }

    public init(palette: CompanionPalette) {
        switch palette {
        case .state: self = .state
        case .fern: self = .fern
        case .rose: self = .rose
        case .sun: self = .sun
        case .slate: self = .slate
        }
    }
}

/// The built-in head accessory (sprout, flower, glasses).
///
/// Distinct from user-designed ``CustomizationItem``s — these are the fixed starter cosmetics.
/// Decoded tolerantly by ``CompanionAppearance``.
public nonisolated enum CompanionAccessory: String, Codable, CaseIterable, Identifiable, Sendable {
    case none
    case sprout
    case flower
    case glasses

    public var id: String { rawValue }

    /// The accessory's name in the wardrobe. Localized in place (Spanish round, 2026-10-20);
    /// `rawValue` is the frozen token.
    public var label: String {
        switch self {
        case .none: String(localized: "companionAccessory.none", defaultValue: "None", bundle: .module,
                           comment: "Wardrobe: no head accessory on the companion")
        case .sprout: String(localized: "companionAccessory.sprout", defaultValue: "Sprout", bundle: .module,
                             comment: "Wardrobe: head accessory, a small leaf sprout")
        case .flower: String(localized: "companionAccessory.flower", defaultValue: "Flower", bundle: .module,
                             comment: "Wardrobe: head accessory, a flower")
        case .glasses: String(localized: "companionAccessory.glasses", defaultValue: "Glasses", bundle: .module,
                              comment: "Wardrobe: face accessory, a pair of glasses")
        }
    }
}

/// What the companion wears on its face (glasses today), apart from ``CompanionAccessory``'s head piece so
/// the two can be worn together. Open-ended: add a case here for each new face piece (a mask, a monocle),
/// then its label, its icon and its pixel art. Decoded tolerantly by ``CompanionAppearance``, so a piece a
/// newer build adds never bricks an older paired device.
public nonisolated enum CompanionFaceAccessory: String, Codable, CaseIterable, Identifiable, Sendable {
    case none
    case glasses

    public var id: String { rawValue }

    /// The piece's name in the wardrobe; `rawValue` is the frozen token.
    public var label: String {
        switch self {
        case .none: String(localized: "companionFaceAccessory.none", defaultValue: "None", bundle: .module,
                           comment: "Wardrobe: no face accessory on the companion")
        case .glasses: String(localized: "companionFaceAccessory.glasses", defaultValue: "Glasses", bundle: .module,
                              comment: "Wardrobe: face accessory, a pair of glasses")
        }
    }
}

/// The built-in clothing option (scarf, sleep cap).
///
/// Fixed starter cosmetics alongside ``CompanionAccessory``; decoded tolerantly by
/// ``CompanionAppearance``.
public nonisolated enum CompanionClothing: String, Codable, CaseIterable, Identifiable, Sendable {
    case none
    case scarf
    case sleepCap

    public var id: String { rawValue }

    /// The clothing item's name in the wardrobe. Localized in place (Spanish round, 2026-10-20);
    /// `rawValue` is the frozen token.
    public var label: String {
        switch self {
        case .none: String(localized: "companionClothing.none", defaultValue: "None", bundle: .module,
                           comment: "Wardrobe: no clothing on the companion")
        case .scarf: String(localized: "companionClothing.scarf", defaultValue: "Scarf", bundle: .module,
                            comment: "Wardrobe: clothing, a scarf")
        case .sleepCap: String(localized: "companionClothing.sleepCap", defaultValue: "Sleep cap", bundle: .module,
                               comment: "Wardrobe: clothing, a nightcap for sleeping")
        }
    }
}

/// The small item rendered beside the companion (mug, book, weight, bottle).
///
/// Fixed starter cosmetics with SF Symbol renderings; decoded tolerantly by
/// ``CompanionAppearance``.
public nonisolated enum CompanionSideItem: String, Codable, CaseIterable, Identifiable, Sendable {
    case none
    case mug
    case book
    case dumbbell
    case waterBottle

    public var id: String { rawValue }

    /// The side item's name in the wardrobe. Localized in place (Spanish round, 2026-10-20);
    /// `rawValue` is the frozen token.
    public var label: String {
        switch self {
        case .none: String(localized: "companionSideItem.none", defaultValue: "None", bundle: .module,
                           comment: "Wardrobe: nothing held beside the companion")
        case .mug: String(localized: "companionSideItem.mug", defaultValue: "Mug", bundle: .module,
                          comment: "Wardrobe: item beside the companion, a mug")
        case .book: String(localized: "companionSideItem.book", defaultValue: "Book", bundle: .module,
                           comment: "Wardrobe: item beside the companion, a book")
        case .dumbbell: String(localized: "companionSideItem.dumbbell", defaultValue: "Weight", bundle: .module,
                               comment: "Wardrobe: item beside the companion, a small dumbbell")
        case .waterBottle: String(localized: "companionSideItem.waterBottle", defaultValue: "Bottle", bundle: .module,
                                  comment: "Wardrobe: item beside the companion, a water bottle")
        }
    }

    public var systemImage: String {
        switch self {
        case .none: "circle.slash"
        case .mug: "mug"
        case .book: "book.closed"
        case .dumbbell: "dumbbell"
        case .waterBottle: "waterbottle"
        }
    }
}

/// The five-way daily wellbeing state the companion renders (thriving … sick).
///
/// Derived from the daily score by the scoring layer and persisted on ``DailyHealthScore``. It
/// never crosses the friend wire directly — the `fuzzy` fold collapses it to the 3-way
/// ``FriendFuzzyState`` first, so friends see vibes, never the granular state.
public nonisolated enum CompanionState: String, Codable, Sendable {
    case thriving = "Thriving"
    case okay = "Okay"
    case tired = "Tired"
    case resting = "Resting"
    case sick = "Sick"

    /// The localized state name.
    ///
    /// This enum had no display property: `rawValue` WAS the on-screen word. It is FROZEN, and more
    /// firmly than most — besides persisting on `DailyHealthScore`, it is byte-mirrored by
    /// `WidgetCompanionState` in the widget extension, which reads the raw string out of the shared
    /// app-group snapshot and re-parses it in a SEPARATE PROCESS. Translating `rawValue` would make
    /// every widget fail that parse and render its no-state fallback, with nothing in the app to
    /// show why. It is also a field of the Coach export schema, which a second app has to read.
    ///
    /// So the raw value crosses process and app boundaries, and only this property is ever read by
    /// a person.
    public var displayName: String {
        switch self {
        case .thriving: String(localized: "companionState.thriving", defaultValue: "Thriving",
                               bundle: .module, comment: "Companion wellbeing state: best of five")
        case .okay: String(localized: "companionState.okay", defaultValue: "Okay",
                           bundle: .module, comment: "Companion wellbeing state: steady")
        case .tired: String(localized: "companionState.tired", defaultValue: "Tired",
                            bundle: .module, comment: "Companion wellbeing state: running low")
        case .resting: String(localized: "companionState.resting", defaultValue: "Resting",
                              bundle: .module, comment: "Companion wellbeing state: deliberately taking it easy")
        case .sick: String(localized: "companionState.sick", defaultValue: "Sick",
                           bundle: .module, comment: "Companion wellbeing state: worst of five")
        }
    }
}
