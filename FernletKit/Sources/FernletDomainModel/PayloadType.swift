import Foundation

// MARK: - Payload classification

// Fernlet's payload vocabulary: `PayloadType`, the token of every payload Fernlet's devices exchange,
// and `ProximityCapability`, the token of every capability they advertise. Carved DOWN into the
// FernletDomainModel module so the persistence/audit DTOs (TrainerAuditEvent's `payloadType`) can
// reference these wire types without an upward edge. The generic types an envelope carries beside its
// token (`PayloadEncryption`, `PayloadSummary` and its `DateRange`) are ProximityKit's, in `Wire/`.
// Codable identity is by rawValue / case structure — moving a type's location does NOT change the
// persisted JSON.

/// Every versioned wire payload type the proximity subsystem exchanges, by reverse-DNS raw value.
///
/// Carved down into DomainModel so the persisted audit row (``TrainerAuditEvent``'s `payloadType`)
/// can reference wire types without an upward edge; ``ConnectionSessionLog`` keeps each envelope's
/// token as a plain string. Raw values ARE the
/// wire identity — never rename a case. Which types must arrive sealed is Fernlet's sealing set
/// (`PayloadRules.fernlet.sealingRequired`, in FernletConnections; ProximityKit's envelope `verify`
/// enforces it); the per-case notes below record each payload's sealing stance and
/// additive-compat behavior (older clients park unknown types instead of dropping the session).
///
/// FernletConnections reads these raw values into `ProximityNamespace.fernlet`'s vocabulary, which is
/// where ProximityKit's core takes every token from; ProximityKit names this type only on the lines
/// `ProximityNamespaceBoundaryTests` allowlists, each leaving with the features that use it.
public nonisolated enum PayloadType: String, Codable, CaseIterable, Sendable {
    // Handshake
    case identityIntroduction  = "fernlet.identity.intro.v1"
    case identityAcknowledge   = "fernlet.identity.ack.v1"
    // QR verification ceremony (bitchat adoptions Increment 4, Docs/Plan-Bitchat-Adoptions-2026-07-25.md):
    // upgrades a non-UWB `awaitingManualCommit` slot to ceremony grade — scan the peer's signed QR,
    // then prove key possession + liveness over the live session. Both sealed (in
    // the sealing set); additive-safe (older clients park them).
    /// Scanner → displayer: a fresh nonce bound to the scanned QR (`VerifyChallengePayload`). Sealed.
    case verifyChallenge       = "fernlet.verify.challenge.v1"
    /// Displayer → scanner: Ed25519 proof over the challenge + QR nonce (`VerifyResponsePayload`). Sealed.
    case verifyResponse        = "fernlet.verify.response.v1"
    // Trainer
    case trainerPlan           = "fernlet.trainer.plan.v1"
    case trainerPlanDelta      = "fernlet.trainer.plan.delta.v1"
    case workoutCompletion     = "fernlet.workout.completion.v1"
    case workoutLiveUpdate     = "fernlet.workout.live.v1"
    // Session control
    case sessionHeartbeat      = "fernlet.session.ping.v1"
    /// **Frozen and parked: parsed, never emitted** (network migration P3 item 3, plan §8.3).
    ///
    /// A goodbye is an UNSIGNED courtesy frame — its whole body is a `PayloadSummary` — so it can
    /// say only "this link is going away", and that is exactly how a receiver must read it: the
    /// peer is treated as **disconnected, not departed** (plan §8.2's "disconnect ≠ removal"). It
    /// deliberately produces no `SignedDepartureRecord`: letting an unsigned frame subtract a
    /// member from a signed roster would make membership forgeable by anyone who can reach the
    /// link, and grow-only records are permanent, so the forgery could never be undone.
    ///
    /// New builds emit ``meshMemberDeparture`` instead, which is signed by the leaver. Decoding
    /// stays for peers built before the transition; `MeshMembershipGoodbyeInterop` states the rule
    /// in one place and `MeshMembershipEventWireTests` holds it.
    case sessionGoodbye        = "fernlet.session.bye.v1"
    // Friends
    /// **Frozen and parked: decoded, never dispatched, never emitted** (network migration P5 item
    /// 13, D-13.5 — the ``sessionGoodbye`` precedent).
    ///
    /// The three friend-photo tokens carried the group-key photo transport: an envelope sealed under
    /// the mesh group key (`friendPhoto`), the announce of what a peer held (`friendPhotoManifest`)
    /// and the ask for what it lacked (`friendPhotoRequest`). Photo content now rides the routed
    /// store — a per-recipient X25519 wrap of a single-use content key under a signed manifest with
    /// an immutable destination set — so branch and epoch no longer decide decryptability, which is
    /// what let item 13 delete two of the three `keyEpoch` gates rather than loosen them.
    ///
    /// They keep their declarations, their frozen `rawValue`s and their sealing-set
    /// membership, and ``FriendPhotoPayload`` / ``FriendPhotoManifestPayload`` /
    /// ``FriendPhotoRequestPayload`` stay decodable, so an older peer's frame is **parked by name**
    /// rather than mis-dispatched or failing a session. Nothing registers them in the handler
    /// registry; a wire token is never reused for a new meaning.
    case friendPhoto           = "fernlet.friend.photo.v1"
    case friendPhotoManifest   = "fernlet.friend.photo.manifest.v1"
    case friendPhotoRequest    = "fernlet.friend.photo.request.v1"
    case recipeShare           = "fernlet.recipe.share.v1"
    /// A peer's current clothing shop — their broadcast, shareable item catalog (Increment 3). Ephemeral:
    /// held in memory only while connected. Buying is local (spend coins + copy the already-received item),
    /// so there is no separate item-transfer payload type.
    case clothingCatalog       = "fernlet.clothing.catalog.v1"
    /// Asks a committed peer to (re)send its `clothingCatalog` (mesh redesign Phase 3a, "Catalog
    /// delivery must not assume commit symmetry"): each side sends this at ITS OWN slot commit, so a
    /// peer whose commit landed later — whose registry gate dropped the early catalog — still receives
    /// one. Carries no payload body; signed like other control payloads but never sealed (nothing to
    /// protect) and deliberately NOT in the sealing set. Additive-safe post-Phase-1: older
    /// clients park unknown types without dropping the session.
    case clothingCatalogRequest = "fernlet.clothing.catalog.request.v1"
    /// A "good vibes" heart sent to a trusted friend in person (`HeartPayload` — id + day key only,
    /// no note, no numbers, no sender state). Always sealed to the recipient like a recipe share.
    case friendHeart           = "fernlet.friend.heart.v1"
    /// An offline "away" heart (`HeartPayload` again), carried INSIDE a heart-drop outer seal via
    /// the CloudKit public-DB dead-drop instead of a live radio (bitchat adoptions Increment 3).
    /// Deliberately NOT in the sealing set: the inner envelope rides with
    /// `payloadEncryption == .none` because the dead-drop's outer prekey/static seal IS the
    /// confidentiality layer, and the opener only ever parses bytes it unsealed itself. Never
    /// dispatched on a live radio — no mesh/presence payload handler registers it.
    case friendHeartDrop       = "fernlet.friend.heart.drop.v1"
    /// **Frozen and parked: decoded, never dispatched, never emitted** (network migration P6 item
    /// 4 — the ``friendPhoto`` precedent, itself the ``sessionGoodbye`` one).
    ///
    /// This token carried the live-session chat transport: one `TempMessagePayload` sealed per
    /// committed slot that advertised the `messages` capability, with no offline queue, so a
    /// message only ever reached peers linked at that instant. Chat now rides the routed store —
    /// a per-recipient X25519 wrap of a single-use content key under a signed manifest with an
    /// immutable destination set — so a message to an admitted member who is not linked right now
    /// is custodied and drained later instead of being dropped.
    ///
    /// It keeps its declaration, its frozen `rawValue` and its sealing-set membership,
    /// and `TempMessagePayload` stays decodable, so an older peer's frame is **parked by name**
    /// rather than mis-dispatched or failing a session. Nothing registers it in the handler
    /// registry; a wire token is never reused for a new meaning.
    ///
    /// The name is load-bearing twice over and the two must not be confused: `PayloadType
    /// .tempMessage` is this parked wire token, while the routed types' `tempMessage`
    /// (`fernlet.mesh.routed-type.temp-message.v1` in Fernlet's namespace) is the LIVE registered
    /// routed type that replaced it.
    case tempMessage           = "fernlet.message.temp.v1"
    /// A one-hop content-moderation report bundle (`ModerationReportPayload`): the sender's OWN
    /// Ed25519-signed report rows about shop items, handed to a vault-trusted friend in person so the
    /// friend's device can tally reports it has personally verified (2026-07-11 ban memo). Always
    /// sealed to the recipient. Additive-safe post-Phase-1 (older clients park it); gated on the
    /// `moderation` capability so a peer that can't handle it is never sent one.
    case itemReport            = "fernlet.item.report.v1"
    /// A friend's current fuzzy wellbeing vibe + avatar appearance (`FriendStatePayload`), exchanged at
    /// an in-person friend session so friends see "vibes, never numbers." Always sealed. Gated on the
    /// `friendState` capability + the `allowNearbyFriendState` opt-in; additive-safe (older clients park).
    case friendState           = "fernlet.friend.state.v1"
    // Group Activities (Phase 6). Small-group, proximity-only. Ride the friend mesh (no new radio /
    // Bonjour service); gated on the `activities` capability; additive-safe (older clients park them).
    /// A host advertises an activity it is running to a committed friend (`ActivityOfferPayload`). Sealed.
    case activityOffer         = "fernlet.activity.offer.v1"
    /// A committed peer asks to join an offered activity (`ActivityJoinRequestPayload`). UNSEALED (mirror
    /// `clothingCatalogRequest`) — it carries only public keys, and the host re-validates the claimed
    /// identity against the transport-verified slot before minting, so nothing here is confidential.
    case activityJoinRequest   = "fernlet.activity.join.request.v1"
    /// The host's signed grant: an invitee-key-bound `ActivityJoinToken` + the current roster snapshot
    /// (`ActivityJoinGrantPayload`). Sealed to the joiner.
    case activityJoinGrant     = "fernlet.activity.join.grant.v1"
    /// A host-signed roster snapshot, gossiped opportunistically to keep members consistent
    /// (`ActivityRosterSnapshotPayload`). Sealed.
    case activityRosterSnapshot = "fernlet.activity.roster.v1"
    /// A version digest exchanged between committed members so the highest verified snapshot propagates
    /// (`ActivitySyncPayload`). Sealed.
    case activitySync          = "fernlet.activity.sync.v1"
    // Mesh
    case meshDescriptor        = "fernlet.mesh.descriptor.v1"
    case meshAdmissionGrant    = "fernlet.mesh.admission.grant.v1"
    case meshAdmissionToken    = "fernlet.mesh.admission.token.v1"
    case meshAdmissionRequest  = "fernlet.mesh.admission.request.v1"
    case meshStateChange       = "fernlet.mesh.state.v1"
    case meshFriendVouchList   = "fernlet.mesh.vouch.v1"
    case meshRemovalProposal   = "fernlet.mesh.removal.proposal.v1"
    case meshRemovalSecond     = "fernlet.mesh.removal.second.v1"
    // Membership events (network migration P3, plan §8.3). Each token is the SAME spelling as its
    // membership-record kind and its Ed25519 signing domain — record kind, wire token and crypto
    // purpose are one frozen English vocabulary, so grepping the token finds every layer that
    // touches those bytes. None is in the sealing set: a membership record is signed gossip
    // that every member must be able to re-broadcast verbatim (plan §10.5), and pairwise sealing
    // would make a record readable only by its first hop. Additive-safe — older clients park them.
    /// A member's own signed statement that it left (`MeshMemberDeparturePayload`). Replaces the
    /// legacy `.sessionGoodbye` as the thing that ends a MEMBERSHIP; a goodbye only ends a link.
    case meshMemberDeparture   = "fernlet.mesh.member-departure.v1"
    /// An admitter's signed credential, kept as a durable record (`MeshMemberAdmissionPayload`,
    /// plan §8.3/§10.5). It carries NO new signed bytes: the record wraps the existing
    /// `MeshAdmissionToken`, still signed under `meshAdmissionTokenV2`, so this token names a frame
    /// and never a signing domain. Re-gossiped so a member admitted by one peer appears on every
    /// member's derived roster — without it a joiner is excluded from the next key distribution.
    case meshMemberAdmission   = "fernlet.mesh.member-admission.v1"
    /// A completed removal: quorum was reached and the tallier signed the evidence
    /// (`MeshMemberRemovalPayload`, plan §8.3/§10.4). Sent to every member EXCEPT the removed one,
    /// who is not told and does not need to be — plan §8.3 excludes a removed member from the new
    /// epoch's key distribution, so the removal reaches them as the key they no longer hold.
    case meshMemberRemoval     = "fernlet.mesh.member-removal.v1"
    /// A final-pair member's signed statement that the mesh is over (`MeshTerminationPayload`).
    case meshTerminated        = "fernlet.mesh.terminated.v1"
    /// A signed summary of the records the sender's ledger holds, so a counterpart can tell it is
    /// MISSING some and ask for a re-gossip (`MeshInventoryDigestPayload`, plan §10.5).
    case meshInventoryDigest   = "fernlet.mesh.inventory-digest.v1"
    /// A signed statement of the epoch branch head(s) the sender is on — the **epoch half** of plan
    /// §10.3's union exchange (`MeshEpochHeadsPayload`, network migration P4 item 3).
    ///
    /// The record half already had frames (`meshInventoryDigest` asks, the record frames answer);
    /// the head half had none, so two branches that both rotated while split could fold only what
    /// each had assembled locally. Signed for the same reason the digest is: the heads are the
    /// input to the successor a merge mints, and an unsigned one could push a mesh toward its
    /// counter cap.
    case meshEpochHeads        = "fernlet.mesh.epoch-heads.v1"
    /// A batch of members' signed statements of their own durable key-agreement public keys — the
    /// **addressing half** of the membership family (`MeshKeyAgreementPayload`, network migration
    /// P6 item 1).
    ///
    /// Same spelling as the signature domain `Signature.meshKeyAgreementV1`, because each ELEMENT
    /// is signed by its own subject under its admitted Ed25519 key; the frame itself is not signed
    /// and its `senderFingerprint` is audit-only. It buys nothing an attacker could not get by
    /// relaying a genuine frame, and — unlike `meshInventoryDigest` — it spends no budget of the
    /// receiver's, so there is nothing for a forged envelope to spend.
    ///
    /// **Addressing, never membership.** It carries no record, cannot create, end or revoke a
    /// membership, and is verified against the admission set the ledger already holds, so it is
    /// deliberately not a fifth membership record kind. Not in the sealing set, for the
    /// reason every other membership frame is not: signed gossip has to cross a divergent pair
    /// verbatim, and a public key is public by definition. Additive — older clients park it.
    case meshKeyAgreement      = "fernlet.mesh.key-agreement.v1"
    /// A member's **signed** proposal to remove another member, which is also the proposer's own
    /// vote (`SignedRemovalProposal`, plan §10.4, network migration P4 item 5).
    ///
    /// Additive beside the frozen, UNSIGNED `meshRemovalProposal` / `meshRemovalSecond` pair
    /// declared earlier, not a replacement for it: those hard-code quorum at two and are what
    /// already-shipped builds speak. The hyphenated spelling is the tell — `removal-proposal` is the signed, quorum-derived
    /// family; `removal.proposal` is the legacy two-party one.
    case meshRemovalProposalSigned = "fernlet.mesh.removal-proposal.v1"
    /// One member's **signed** vote on an open removal proposal (`SignedRemovalVote`, plan §10.4).
    ///
    /// Never a record: the receiver tallies it against its OWN merged roster, and an incomplete
    /// proposal expires after five minutes leaving no trace. Only the completed removal
    /// (`meshMemberRemoval`) is durable.
    case meshRemovalVote       = "fernlet.mesh.removal-vote.v1"
    /// The origin-signed description of one routed item — id, type, ciphertext hash and size,
    /// immutable destination set, expiry, and a per-recipient content-key wrap
    /// (`MeshRoutedManifestPayload`, network migration P5 item 1, plan §11). Same spelling as
    /// `Signature.meshRoutedManifestV1`: token, record and signing domain are one vocabulary.
    ///
    /// NOT in the sealing set, on purpose: a custodian forwards the origin's exact signed
    /// object inside its own envelope, and pairwise sealing would make the manifest readable only
    /// by its first hop. Confidentiality is the wrap, not the envelope — every roster member (all
    /// of whom are destinations) can read the type token, size and destination fingerprints.
    /// Additive: older builds park the token (`isUnknownPayloadType`) and still verify the envelope.
    case meshRoutedManifest    = "fernlet.mesh.routed-manifest.v1"
    /// One origin-signed slice of a routed item's ciphertext — mesh, item, origin, the whole
    /// item's content hash, `chunkIndex` of `chunkCount`, this slice's own hash, the item's expiry
    /// and the slice itself (`MeshChunkPayload`, network migration P5 item 2, plan §11). Same
    /// spelling as `Signature.meshRoutedChunkV1`: token, record and signing domain are one
    /// vocabulary.
    ///
    /// NOT in the sealing set, on purpose: the payload is ALREADY ciphertext under the
    /// item's own content key, and a custodian must be able to re-broadcast the origin's exact
    /// signed object verbatim — pairwise sealing would make a chunk readable only by its first hop
    /// and forbid the relay plan §11 requires. Confidentiality is the per-recipient wrap in the
    /// manifest, not the envelope.
    /// Additive: older builds park the token (`isUnknownPayloadType`) and still verify the envelope.
    case meshRoutedChunk       = "fernlet.mesh.routed-chunk.v1"
    /// A custodian's signed statement that it durably holds one routed item's COMPLETE ciphertext
    /// — mesh, item, the item's origin, its content hash, the custodian, the durable custody instant
    /// and the item's expiry (`MeshCustodyReceiptPayload`, network migration P5 item 3, plan §11).
    /// Same spelling as `Signature.meshCustodyReceiptV1`: token, record and signing domain are one
    /// vocabulary.
    ///
    /// NOT in the sealing set, on purpose: a receipt is a plan §3.2 union record that members
    /// must be able to forward verbatim so they converge on delivery state, and pairwise sealing
    /// would make one readable only by its first hop. It carries no content — custody is not
    /// delivery, and the bytes it is about stay in the custodian's sealed sidecar.
    /// Additive: older builds park the token (`isUnknownPayloadType`) and still verify the envelope.
    case meshCustodyReceipt    = "fernlet.mesh.custody-receipt.v1"
    /// A DESTINATION's signed statement that one routed item reached it, finally — mesh, item, the
    /// item's origin, its content hash, the recipient, the durable final-ack instant and the item's
    /// expiry (`MeshRecipientReceiptPayload`, network migration P5 item 4, plan §11). Same spelling
    /// as `Signature.meshRecipientReceiptV1`: token, record and signing domain are one vocabulary.
    ///
    /// NOT in the sealing set, on purpose: a receipt is a plan §3.2 union record that members
    /// must be able to forward verbatim so they converge on delivery state, and pairwise sealing
    /// would make one readable only by its first hop. It carries no content and no ack STAGE — what
    /// made the item final is resolved from the origin-signed type token, never stated by the signer.
    /// Additive: older builds park the token (`isUnknownPayloadType`) and still verify the envelope.
    case meshRecipientReceipt  = "fernlet.mesh.recipient-receipt.v1"
    /// An advertiser's signed summary of the ROUTED CONTENT it holds — its mesh, a minimal
    /// fingerprint table and one entry per live held item, each naming the signed `(origin, itemID)`
    /// pair, whether the manifest is held, the item's chunk count, the exact held-chunk bitmap and
    /// the custody/recipient receipt signers (`MeshRoutedInventoryPayload`, network migration P5
    /// item 5, plan §11). Same spelling as `Signature.meshRoutedInventoryDigestV1`: token, record
    /// and signing domain are one vocabulary.
    ///
    /// **Not `meshInventoryDigest`.** That token summarises a MEMBERSHIP LEDGER with four counts and
    /// a rollup hash; this summarises a routed STORE with per-item lists. The two wire spellings
    /// deliberately share the `inventory-digest` stem — a grep finds both families — so the
    /// separation that holds is over Swift value types: no routed type carries `InventoryDigest`, no
    /// membership type carries `Routed`.
    ///
    /// NOT in the sealing set, on purpose: signed-and-unsealed is what lets a frame cross a
    /// DIVERGENT pair, the same property that carries `meshInventoryDigest` and `meshEpochHeads` over
    /// a reconciling tunnel. A sealed routed digest would be dropped in exactly the partition the
    /// drain exists to heal. It carries no content, no destination set and no type token — only what
    /// is held. Additive: older builds park the token (`isUnknownPayloadType`) and still verify the
    /// envelope.
    case meshRoutedInventoryDigest = "fernlet.mesh.routed-inventory-digest.v1"
    /// One device's signed answer to another's routed-inventory advertisement: the mesh, WHOSE
    /// advertisement is being answered, WHICH advertisement (its own signed instant), and the single
    /// bit "my delta against it is empty" (`MeshRoutedDrainAnswerPayload`, network migration P5
    /// item 6, plan §11, §10.3). Same spelling as `Signature.meshRoutedDrainAnswerV1`: token, record
    /// and signing domain are one vocabulary.
    ///
    /// **Not `meshRoutedInventoryDigest`.** That token says what a disk holds; this one says what
    /// comparing two such statements produced — one Bool, no entry list, no member table, no item
    /// id. Signed rather than unsigned because the bit is a **recorded fact**: the merge window is
    /// gated by the membership digest and not by quiescence, but the bit is stored per peer, counted
    /// onto the merge's audit line and is the input to a future capacity surface, so a forged `true`
    /// poisons all three.
    ///
    /// NOT in the sealing set, on purpose: signed-and-unsealed is what lets a frame cross a
    /// DIVERGENT pair, the same property that carries `meshInventoryDigest`, `meshEpochHeads` and
    /// `meshRoutedInventoryDigest` over a reconciling tunnel. It carries no content, no destination
    /// set and no type token. Additive: older builds park the token (`isUnknownPayloadType`) and
    /// still verify the envelope.
    case meshRoutedDrainAnswer = "fernlet.mesh.routed-drain-answer.v1"
    // Group encryption (Phase 3)
    case meshKeyRotation       = "fernlet.mesh.key.rotation.v1"
    case meshKeyAck            = "fernlet.mesh.key.ack.v1"
    case meshRotationSync      = "fernlet.mesh.rotation.sync.v1"
    /// The closed-mode wrapper: an inner control payload sealed under the group key.
    ///
    /// **Received, never sent, since P5 item 13.** Its seal half went with `sendEncryptedMetadata`,
    /// whose only two call sites were the retired photo-manifest pull; the receive door survives
    /// with its two CONTROL arms (`meshDescriptor`/`meshStateChange`, `meshAdmissionGrant`) and with
    /// its `keyEpoch` compare deliberately retained (D-13.5b) — the two CONTENT arms are what
    /// retired, and deleting a compare over the arms that remain would be loosening a gate in place.
    case meshEncryptedMetadata = "fernlet.mesh.encrypted.meta.v1"
    case meshCoordinatorBeacon = "fernlet.mesh.coordinator.beacon.v1"
    // Diagnostic
    case inspectorEcho         = "fernlet.diagnostic.echo.v1"
    // Road trips (World-RoadTrip-Spec, owner-approved 2026-11-10, PR 2 "Mesh exchange")
    /// A road trip's direct, phone-to-phone message (`RoadTripPayload` in FernletSocial): the invite a
    /// hangout member sends when they start a trip, each friend's Join or Not this time, and the
    /// catch-up swap at a stop (the road each member was there for, who maps, and whether the trip
    /// ended). One token for the three kinds, told apart by the payload's own `kind`. Always sealed (it
    /// carries where the car went); sent only to a committed, vault-trusted (kept) friend that
    /// advertises the `roadTrip` capability, over the captured-slot feature send, never as a routed
    /// row. Appended last, after the diagnostic echo: a new case never reorders the frozen ones.
    /// Additive-safe (older clients park it).
    case roadTrip              = "fernlet.road-trip.v1"
    // Households (household step 2c, joining in a hangout)
    /// A household's joining message, phone to phone in a hangout (`HouseholdJoinPayload` in FernletSocial):
    /// the ask (the household's name, who lives there and how it shares food, never a key, a row or a link), the
    /// yes or not yet, the hand-over (the household's keys, its roster and its newest text rows, bounded), the
    /// newcomer's way in to their shelf, the request it consents to, the consent, the signed `added` statement,
    /// and the asker stopping. One token for the eight kinds, told apart by the payload's own `kind`, as the road
    /// trip's. Always sealed (the hand-over carries the household's keys); sent only over a committed, verified,
    /// direct link to a person this phone has not blocked who advertises the `household` capability, over the
    /// captured-slot feature send, never as a routed row. Appended last, after the road trip's: a new case never
    /// reorders the frozen ones. Additive-safe (older clients park it).
    case householdJoin         = "fernlet.household.join.v1"

    // Sharing a workout with someone nearby (2026-12-12)
    /// One workout, as its exchange packet, to a nearby Fernlet (`ProximityWorkoutSharePayload` in
    /// FernletSocial). Always sealed; sent only over the workout lane's own radio, which a Fernlet from
    /// before it never advertises, so one is never sent it. Appended last.
    case workoutShare          = "fernlet.workout.share.v1"

    // A household's phones catching up when they are near each other (household step 3a)
    /// One message of a catch-up between two devices of one household (`HouseholdCatchUpWire` in
    /// FernletSocial): who is in, the keys' wraps and what passes only in person, as the household core's own
    /// binary messages, told apart by a byte inside. Always sealed; sent only over the household radio's own
    /// row, to the one device its code named, whose key was verified. Appended last.
    case householdCatchUp      = "fernlet.household.catch-up.v1"

    // Walks together in a hangout (household step 4c)
    /// One walk message, phone to phone in a hangout (`HouseholdWalkMessage` in FernletSocial): a walk just
    /// started that a linked person may join, that walk being over, or the answer that someone joined it. Only an
    /// opaque walk id and its start, never a place, route, distance or name. Always sealed; sent only over a
    /// committed, verified, direct link to a person this phone has not blocked, over the captured-slot feature
    /// send, never as a routed row. No capability: a build from before it drops the unknown token. Appended last.
    case householdWalk         = "fernlet.household.walk.v1"
}

/// Feature capabilities a device advertises in the identity handshake (Proximity Mesh Redesign
/// Phase 1). Carried on the wire as raw-string arrays (`[String]`), never as this enum, so a
/// capability token minted by a NEWER build survives decode on an older client (the same
/// forward-tolerance stance as the parked `payloadTypeToken` on the envelope). Senders skip
/// payload kinds the peer hasn't advertised — see `ProximityCoordinator.PeerIdentity.supports(_:in:)`.
public nonisolated enum ProximityCapability: String, Codable, CaseIterable, Sendable {
    /// Friend-mesh photo sharing (the original friend-mesh feature; also what a legacy peer
    /// whose intro predates capability advertisement is assumed to support).
    case photos
    /// Clothing-shop catalog exchange (registers on the mesh in Phase 3).
    case shop
    /// In-person friend hearts (moves onto the presence layer in Phase 4).
    case hearts
    /// Session-scoped temporary messages (Phase 5).
    case messages
    /// One-hop content-moderation report relay (Phase 3b).
    case moderation
    /// Fuzzy wellbeing state + cached appearance exchange (Phase 4).
    case friendState
    /// Small-group Group Activities: signed roster + invitee-key-bound join tokens (Phase 6).
    case activities
    /// wire2 sealed-payload framing (bitchat adoptions Increment 2): sealed payload bodies between
    /// two `wire2` peers are deflate-compressed and padded to size buckets BEFORE sealing, so an
    /// observer can't size-class them. A wire format, not a user feature — advertised
    /// unconditionally by every build that ships it.
    case wire2
    /// Offline "away" hearts via the CloudKit dead-drop (bitchat adoptions Increment 3): this peer
    /// mints/gossips one-time prekey bundles and understands `friendHeartDrop`. Advertised only
    /// when the user opted into away delivery (`heartsAwayDelivery`).
    case heartsAway
    /// Road trips (World-RoadTrip-Spec, owner-approved 2026-11-10): this build understands the
    /// `roadTrip` payload (invite, join answer, catch-up). A capability of the build, not a user
    /// opt-in — advertised unconditionally, last in the signed array (after `hearts`), so no existing
    /// token moves. Declared last for the same reason: `.fernlet`'s known list is this enum's order.
    case roadTrip
    /// Households (household step 2c): this build understands the `householdJoin` payload (the ask, the answer,
    /// the hand-over and the steps that add a phone in person). A capability of the build, not a user opt-in —
    /// advertised unconditionally, last in the signed array (after `roadTrip`), so no existing token moves; the
    /// exchange's own gate decides whether anything is sent or taken. Declared last for the same reason.
    case household
    /// Recipes and workouts over a hangout's own link (2026-12-17): this build takes the `recipeShare` and
    /// `workoutShare` payloads from a person linked in the hangout, and the person's nearby-shares switch is on.
    /// Advertised only then, last in the signed array (after `household`), so no existing token moves, and a
    /// sender lists only people a share would reach. Declared last for the same reason.
    case shares
}
