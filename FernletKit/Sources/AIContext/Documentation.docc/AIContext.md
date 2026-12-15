# ``AIContext``

The AI control plane: typed de-identified payloads, the capability-capped routing ladder, the daily call budget, and the device-local "what left my device" audit log.

## Overview

`AIContext` is the sanctioned-egress layer of Fernlet's S3 privacy wall for AI work. In the
FernletKit dependency DAG it sits at Layer 4 with exactly one in-package dependency —
`FernletDomainModel` (for `AIDestination`, `AIStatus`, `MealType`, `TierTwoMemoryRecord`,
`DiagnosticLanguage`, and the `EnumDecodeCompat` freeze/park helpers) — and it never imports a
`Private*` store, a persistence module, or any platform framework beyond Foundation (plus a
system-framework `canImport(FoundationModels)` guard for error classification, which adds no SwiftPM
edge). The walled `AIProviders` module and the app-target AI call sites both import it, and the
build-enforced wall (`DIAGNOSE_MISSING_TARGET_DEPENDENCIES=YES_ERROR`, see
`Scripts/spm-wall-check.sh`) guarantees that the ONLY route from user data to a model prompt is
through the typed payloads defined here. The module is not *inside* the wall and not *outside* it —
it IS the gate in the wall.

The pieces fit together as one dispatch pipeline. A call site builds an ``AIContextPayload``
conformer — the de-identification contract, where each payload type enumerates the exact fields
that may enter a prompt and anything unexpressed cannot reach the model. It then asks a
``FernletAIGate`` (rebuilt per call by the app so the stored `FernletSettings.aiStatus` intent is
fresh) to resolve the task: the gate overlays the stored intent with the device-local
``AICallQuota`` via ``AIStatusOverlay``, hands the effective status to ``FernletModelRouter``, and
the router walks the task's ``AICapabilityTier`` escalation ladder capped by ``AIDeviceCapability``.
The result is an ``AIRouteResolution`` — a concrete `AIDestination` to dispatch (charging exactly
one call against the daily budget at that single decision point), or a deterministic fallback with
an ``AIDeterministicReason`` the caller must honor with its non-AI path. After (or, for off-device
destinations, *before*) the call, the site records an ``AIAuditEntry`` in ``AIAuditLog``.
``MemoryAgent`` guards the one road from Tier-2 behavioral memories into prompts.

Two reads on the gate charge nothing (2026-11-30). ``FernletAIGate/canDispatch(tier:userInvoked:)``
answers whether a call would be dispatched right now, so a surface offers an AI action only when it
could run (the Food page's meal-retry card hides otherwise); the real call still resolves and
charges through ``FernletAIGate/resolveRoute(tier:userInvoked:)``. ``FernletAIGate/onDeviceAvailability``
(through ``FernletModelRouter/onDeviceAvailability``) says why the on-device model cannot run, so a
caller can turn a ``AIDeterministicReason/deviceIncapable`` fallback into the reason the person can
act on (Apple Intelligence off, still downloading, the app's language) instead of blaming the device.

**Travel cities in memory (2026-11-15; the guard rail is the orchestrator's call, flagged for the
owner).** A travel day's city name (city only, no airport codes, times or coordinates) may enter
Tier-2 memory, only while the AI runs on device. The app reads that from the `light` tier itself
(`FernletStore.tierTwoMemoryAIRunsOnDevice`: no off-device escalation and an on-device-only ladder),
because Tier-2 text reaches a prompt only through ``MemoryAgent`` into `light` work, which
``FernletModelRouter`` pins on-device and fails closed. With the rule false, the travel note is
written without its city. `TODO(P2-B)`: Phase 2's Private Cloud Compute and BYOK destinations must
honour this rule — memory that may leave the device must not carry a city.

A meal photo has a tier of its own, ``AICapabilityTier/picture`` (owner, 2026-12-12): the one photo a
person asks Fernlet to identify may be read by the on-device model, and by nothing else. Its ladder has
one rung, so a server rung added later can't reach it, and the router fails closed on it as on `light`.
``MealPhotoPayload`` carries the typed name beside the picture; the picture is never a payload field.
It may also carry a ``MealPhotoPlaceHint`` (owner, 2026-12-14): the name of a place Fernlet knows, or of a
restaurant the person just arrived at, and up to five meals logged there, as a hint. It is chosen in memory
for the one call, never saved or shown, and the audit log names only `placeName` and `placeMeals`.

Three hard privacy invariants are enforced in code, not convention. First, the `light` tier
(journal- and memory-adjacent work) can never resolve to a destination whose `leavesDevice` is true
— ``FernletModelRouter`` asserts this at resolution time and fails closed in release builds. That
pin is what makes ``JournalSummaryPayload`` — the one payload that carries journal text, for the
journal → Core Memory summary (owner decision 2026-09-23) — safe to exist: its tier is pinned to
`light` on the type itself (``JournalSummaryPayload/capabilityTier``), it is ambient work that falls
back in the sleepy band, and it is absent from ``MemoryAgent/allowedPayloadKinds``, so its prompt
gets the entry and nothing else. Second,
a provider content refusal never steps down the ladder: re-sending the same health-adjacent data to
a different vendor would widen the leak, so `contentRefusal` terminates to the deterministic
fallback. Third, everything this module tracks is device-local by construction: the quota counter
and the audit log are reached only through the injectable ``AICallQuotaStore`` and
``AIAuditLogPersisting`` seams (concrete `UserDefaults`- and file-backed stores live in the app
target and are never nameable from the walled module), and neither ever enters `FernletSnapshot`,
CloudKit, the sealed backup, or the data export. The derived `.sleepy` / `.resting` states are
likewise never written back into synced settings — device A's usage must not throttle device B.

The audit log deserves special care when editing. ``AIAuditEntry`` stores metadata only — payload
kind, destination, model identifier, outcome, field *names*, and a character count — never prompt
text or values. Destinations that leave the device must record at DISPATCH and update the outcome at
completion, so a crash mid-flight cannot hide an egress. Its two persisted enums
(`AIDestination`, ``AIAuditOutcome``) follow the `EnumDecodeCompat` freeze/park discipline: an
unknown future token freezes to a default and parks the raw token, and any UI must prefer the parked
token because the freeze defaults deliberately read in the privacy-worst direction.

Concurrency is simple by design: the target has no `MainActor` default isolation; every type is a
`Sendable` value type or caseless-enum namespace except ``AIAuditLog``, an `actor` that serializes
records arriving from arbitrary tasks. Nothing here does I/O of its own beyond the injected seams,
so gate resolution is safe to run on the main thread immediately before an `await` on a model
session. Today only the on-device Foundation-model rung (and the distinct, settings-gated
web-nutrition lane — the typed product search and, since 2026-09-24, the tap-per-lookup Open Food
Facts barcode lookup, audited as ``BarcodeLookupPayload``) is reachable; the PCC and BYOK rungs are encoded in the ladders but
report unavailable on the installed SDK, so the router lands on-device or deterministic everywhere.

### Localization: every string in this module is a token

Nothing in `AIContext` is display copy, and two families of literal here are load-bearing enough
that translating them breaks behavior silently. The `payloadKind` values
(`"companion-thought"`, `"food-selection"`, …) are the audit trail's key AND the input to
``MemoryAgent``'s allowlist, which is a fail-closed gate: a kind that is not in
``MemoryAgent/allowedPayloadKinds`` gets `""` back from `filteredContext` — no throw, no log, just a
prompt without the behavioral memory it asked for. No prompt asks today: ``CompanionThoughtPayload`` has
carried the companion's name, signals and a mood word only since 2026-12-12. `TierTwoMemoryRecord`'s
`confidence` (`"low"`/`"medium"`/`"high"`) is compared the same way. Prompt vocabulary is the third
case: strings that reach a model must stay in one stable language, or the model's grounding shifts
per device locale with nothing to catch it. Where a human-readable name is genuinely needed, add a
separate display property in the UI layer and leave the token alone.

### Prompt language (localization plan §5.1)

Instructions stay English. What follows the app's language is a line ``AIPromptLanguage`` appends:
a prose prompt (companion thought, journal memory line) answers in the app's language,
with tú and the person's grammatical gender for Spanish; a catalog prompt (dish decomposition,
candidate selection, ingredient substitution, the workout adjuster) reads the person's language but
keeps every field code matches in English. Each payload carries its ``AIPromptLanguage`` and appends
its ``AIPromptLanguage/includedFieldNames`` (`promptLanguage`, and `termOfAddress` when an address is
sent) to its own, so the audit log names what was added. In English every line is nil and every
field list unchanged. Whether the model may work in the app's language at all is decided in
`AIProviders`' `OnDeviceModelLanguage`, which reports ``OnDeviceModelAvailability/languageNotSupported``
and so routes every call site to its deterministic path.

## Topics

### Typed payloads (the de-identification contract)

- ``AIContextPayload``
- ``FoodSelectionPayload``
- ``MealDecompositionPayload``
- ``WebNutritionLookupPayload``
- ``BarcodeLookupPayload``
- ``CompanionThoughtPayload``
- ``AISignalSummary``
- ``WorkoutAdjustmentPayload``
- ``IngredientSubstitutionPayload``
- ``WebPageNutritionExtractionPayload``
- ``RecipeExtractionPayload``
- ``JournalSummaryPayload``
- ``MealPhotoPayload``
- ``MealPhotoPlaceHint``

### Prompt language

- ``AIPromptLanguage``

### Dispatch gate and routing

- ``FernletAIGate``
- ``FernletModelRouter``
- ``AICapabilityTier``
- ``AIRouteResolution``
- ``AIDeterministicReason``
- ``AIRouteFailureReason``

### Device capability

The provider also names, for display, why the on-device model cannot run when it cannot
(``OnDeviceModelAvailability``): the app's Settings "Today" row shows that reason ahead of the effective
status, whose counter never moves on a device that cannot run the model (2026-10-16). Routing reads
only ``AIDeviceCapability``.

- ``AIDeviceCapability``
- ``AIDeviceCapabilityProviding``
- ``StaticAIDeviceCapabilityProvider``
- ``OnDeviceModelAvailability``

### Model-call time limits

Every on-device model call runs through ``AIModelDeadline/run(_:_:)`` with the budget of its kind
(owner's pick 2026-12-01, state-machine map `ai-provider-call#2`): 45 s to read a recipe or product
page, 20 s for a swap or "Adjust with AI", 30 s for background work. A call that runs over is
cancelled and throws ``AIModelTimedOut``, which each caller handles as it handles a model error, and
which the audit log files as a fallback. The meal cascade (15 s) and the Home thought (3 s) keep their
own, shorter races in the app.

- ``AIModelDeadline``
- ``AIModelTimedOut``

### Model errors

iOS 27 throws a different error type from iOS 26 for the same failure. ``AIModelFailure`` names both
in one place, so ``AIAuditOutcome/fromModelError(_:)`` and the importers' error sentences read the
same on either system. Its iOS 27 half is compiled only with the iOS 27 SDK or later.

- ``AIModelFailure``

### Daily call budget

- ``AICallQuota``
- ``AIStatusOverlay``
- ``AICallQuotaStore``

### Audit log

- ``AIAuditLog``
- ``AIAuditEntry``
- ``AIAuditOutcome``
- ``AIAuditLogPersisting``

### Memory gatekeeping

- ``MemoryAgent``
