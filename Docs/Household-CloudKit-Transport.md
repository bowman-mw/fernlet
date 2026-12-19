# How a household is carried over iCloud

Household step 2b, built 2026-12-03. **Switched on 2026-12-17** (`HouseholdBuild.isSwitchedOn`, step 2e): the app makes
a carrier and a refresher where a household is open (`HouseholdRuntime`). A household is read only while Fernlet is in
front: the app has no method that is handed a push. This page is for whoever reads or changes the code next. The rules
come from the household plan (a local file of the owner's); where this page and the code differ, the code is right and this page is to be mended.

The core (`FernletHousehold`) decides what is true and what belongs on a shelf. It never imports CloudKit.
The carrier (`CloudKitSync`) moves sealed bytes and never imports the core. Both see only the seam in
`FernletDomainModel`: `HouseholdTransport.swift` (shelves) and `HouseholdAccount.swift` (the drawer, the
account).

## Zones and names

| Zone | What is in it | Who reads it | Follows iCloud sync? | "Delete iCloud data" | Delete Everything |
| --- | --- | --- | --- | --- | --- |
| `hh-…` the shelf | What this person shares with the household | The others, read-only, through a share | No: its yes is joining | Stays | Goes |
| `ho-…` the drawer | Just you groceries, Mine tubs, answers | The person's own devices | Yes | Goes | Goes |
| `hb-…` the blocks | Who this person has blocked | The person's own devices | No: a block belongs to the household | Stays | Goes |

- All three are in the owner's **private** database, in the households' own container,
  `iCloud.MBO.Fernlet.Household` (owner, 2026-12-11), apart from Fernlet's `iCloud.MBO.Fernlet`. Others read a shelf in
  their **shared** database.
- A name is the prefix and 32 hex digits of an HMAC under the household's name key
  (`HouseholdZoneNames.swift`), so every device of a person works out the same names, two devices make one
  shelf, and no two shelves look related. **Frozen**: a build that named zones another way would make a
  second shelf. The generation in it is 0, and moves only with the link way in (below).
- One record type, `HouseholdRow`: `payload` (sealed, padded to one of nine sizes) and, on a shelf,
  `photo` (sealed). Record names are HMACs. No index, no query: zones are read by their changes and
  deleted whole. The owner deployed the type to Production on 2026-12-12
  ([CloudKit-Schema-Deploy.md](CloudKit-Schema-Deploy.md)).
- **The birth record** (`birth`): one empty record every zone gets when it is made. Apple's creation date
  on it is the zone's age. A fixed name has one danger, that a delete tried again later hits a zone made
  since under the same name; the birth record is how they are told apart, never a link and never a
  device's clock. The core never sees it. In the root-record shape it is also the root.
- **`clock-…`**: a Delete Everything saves and removes one throwaway record to read Apple's clock, and
  corrects the time it was tapped by the difference.
- **The presence record** (`HouseholdCloudLimits.presenceName`): one empty record a device writes when it
  joins on a shelf that was there already. Its date tells whoever decides whether to delete the shelf
  after a going that the person is back, before anything else of theirs could go up.
- **Every request goes through a guard** (`HouseholdCloudGuard.swift`): nothing more is asked once the
  household is stopped (decoy, pause, wipe), while iCloud asks for a pause, or once the account's tag
  changed in the middle of a call. Whose account it is is asked again before a zone or share is made,
  after it is made, and before a loss of one's own shelf is believed.
- **Blocking holds back everything.** After somebody is blocked, nothing goes up until `arrange` reports
  that the shelf's readers are set without them (`readersAreOwed`); an account a blocked person's way in
  names is not let in through anybody else's either (`barred`).
- **A device says how its shelf is reached when it differs from what that device last said**, not from
  what the roster shows, and a `link` is dated just above every other statement of its person's, so one
  wrong clock cannot make a device sign one at every reading.

## The two settings

`HouseholdCloudSettings` holds the two things the two-account test decides, and nothing else does. All four
combinations are built and tested.

- **Shape.** `wholeZone` (first choice): the zone is shared whole. `rootRecord`: the birth record is shared
  and every row is its child, for if a whole zone disappears when a second person joins. Nothing above the
  carrier knows which.
- **Way in.** `byRecordID` (first choice): each person is added by the record id Apple made for them in this
  app, and taken off the same way. `byLink`: anyone who holds the link may read; such a link cannot be
  taken back from one person, so after a going is a day old the shelf **moves** to the next generation's
  name and the old zone keeps, for 60 days, only what shows the way (roster rows and key wraps).

How a shelf is reached (record id, zone, link) is `HouseholdCloudWayIn`: frozen bytes inside signed
statements, the same for both ways in. A link is followed only on iCloud's own hosts, where it leads is
looked at first, and nothing is joined that is not the zone the statement named.

## The parts

| File | What it decides |
| --- | --- |
| `HouseholdCloudDatabase` (in `HouseholdCloudTypes.swift`) | The seam to iCloud: plain values, one error type. The tests' is a fake |
| `HouseholdCloudKitDatabase.swift` | Nothing. The only file that speaks CloudKit for households |
| `HouseholdCloudTransport` + `Reading`, `Others`, `Sharing`, `Saving` | Reading in parts, what counts as gone, who reads, writing against change tags, the private zones |
| `HouseholdCloudAccountKeeper` + `Wipe` | What is done once for a whole account: subscriptions, leaving, deleting, Delete Everything |
| `HouseholdCloudState.swift`, `HouseholdCloudPending.swift` | What is remembered on this device, and what is owed |
| `HouseholdPush.swift` | Whether a silent push is the household's. Nothing in the app asks it: no method is handed a push |
| `HouseholdRefresher` (in `FernletHousehold`) | When anything is read or sent, only while Fernlet is in front |

Rules worth knowing before changing any of it:

- **One device out is not the person out.** The carrier never acts for the account by itself. It makes the
  shelf again only when told to, changes readers only in `arrange`, deletes the shelf only when the keeper
  agrees, and leaves nobody's shelf.
- **Nothing absent is a removal.** Every loss of somebody else's shelf, whatever Apple's reason, is one
  case, *gone*; a shelf never read, or not reachable just now, is *unreachable*, which means nothing.
- **Positions move only at `settle()`**, after the core has written down what it was handed.
- **Another account stops everything.** The account's tag, the record id first worked under and the owner
  in the roster's way in are compared before each piece of work.
- **Everything owed is written down first** (a going, a Delete Everything), is tried again at each opening,
  and belongs to one account. `mayContinue` is asked before every request, but for Delete Everything's: a
  silent wipe runs inside the decoy it opens.

## What is behind which setting, and how it is tested

Section 13's table, one line a fact. "Fake" is a switch of `HouseholdFakeSettings` in
`Tests/FernletTests/Household/Cloud/HouseholdFakeICloud.swift`; the household scenarios there run under
them, and under every combination of the two settings.

| Nobody has proved | Contained in | Tested by |
| --- | --- | --- |
| What members see of each other's Apple Account | Not code: only the record id is read | `NoTrackingBoundaryTests`, `HouseholdCloudKitMappingTests` |
| Finding a person by record id | The way-in setting | Fake: lookups refused; the link ways |
| Accepting with no `CKSharingSupported` in Info.plist | `join`, and Info.plist | Real accounts only |
| The whole zone staying when a second person joins | The shape setting | Fake: the zone vanishes on the second join |
| The link of a zone shared again | Every link travels in a signed `link` statement | Fake: a share made again has a new link |
| Making a share in a family that has room | Health `noRoomToShare`; the shelf waits | Fake: sharing alone is refused |
| `cloudkit.share` in production | The container's schema; no code | Owner's deploy, by eye |
| Whose iCloud pays, and a full owner | `storageFull` from a save | Fake: full account |
| What others get when a share, zone or data goes | All of it is *gone*, and *gone* removes nothing | Fake: every reason, or only "missing" |
| Whether a leaver's going shows on the share | Readers are set to the roster's list, whoever is shown | Fake: leaving unseen |
| One's own zone after an encrypted-data reset or a purge | "My shelf is gone"; nothing is sent again by itself | Fake: both reasons on one's own zone |
| A zone deleted and made again under one name | Birth record's tag and date; positions dropped | Fake: positions expire, or read on; four kinds of news |
| iOS showing something by itself | Apple's screens; words only | Real accounts only |
| A child account in a share | Health `restricted` | Fake: restricted account |
| A reading member really can't write | Signatures and merge rules refuse it anyway; writers are set back | Core suites; fake: a writer on the share |
| Our zone beside the mirror's | Zone names; only household zones are ever named | The one-phone check |
| Our push method beside the mirror's pushes | Not in the app; `HouseholdPush.isOurs` is ready for it and called by nothing | `HouseholdPushTests`; the one-phone check |
| Which of its own changes a device hears of; pushes late, doubled, never | The push is a hint; opening is what is relied on | Fake: five kinds of delivery |
| A subscription refused, or missing in production | Recorded (`wasRefused`), never shown | Fake: refused |
| Two devices of one account | Fixed names, birth records, the keeper's dates | Two-device scenarios; `HouseholdAccount…Tests` |
| Records twice, old versions late, long pages | Reading by name and stamp | Fake: each, and together |

## What only real accounts can show

Two Apple Accounts: whether a whole zone survives a second person; whether lookup by record id works;
whether `accept` works without the plist key; what a participant sees of another; what each side gets when
a share or zone ends; whose storage pays; whether a silent subscription on the shared database fires for a
reader, how fast and how often; `cloudkit.share` in production.

One account with two devices: both writing one zone and their conflicts; a zone made again under one name
as the other device sees it; record-zone subscriptions beside the mirror's own.

## The live check

A household zone can no longer disturb the app's own sync: since 2026-12-11 households have a container of their own
(the plan's fallback, section 13), which `NSPersistentCloudKitContainer` never opens. So the one-phone check that
watched the two side by side is not needed, and was never run.

`HouseholdLiveCheckTests` is still the way to try every call one account can make, in CloudKit's development
environment. It runs only where `FERNLET_HOUSEHOLD_LIVE` is set (`calls`, `make` or `remove`), on a device signed in to
iCloud, and records one issue on purpose for each share shape: what an old reading position gives after a zone was
deleted and made again under its name (plan section 18, D4). It leaves things in the households' Development schema
only.

Still to check, if the app ever gets a push method: that method beside the mirror's pushes, since both arrive at one app.

## The off switch

`HouseholdBuild.isSwitchedOn` set back to `false` is the off switch, since 2026-12-16. In a release build it pauses a household
that is already on a device (`HouseholdBuild.isPaused`, through the one gate, as an age pause does): nothing is read, sent or
deleted. The household's page stays in Settings there, Leave works (the word of it goes up once a build runs households again),
and Delete Everything and "Delete iCloud data" still empty the account (`HouseholdCloud.isNeededHere`). A Debug build never
pauses, since its tests open households while the switch is off; `HouseholdState.isPausedForTesting` stands in.

## What step 2e flipped, and what is left

Households were switched on on 2026-12-17. Of what this page listed for that day:

1. **Left: the two-account test.** `HouseholdCloud.settings` still holds the plan's first choices (shape, way in), and the
   rows above say what was known when they were written.
2. **Done: the schema deploy** ([CloudKit-Schema-Deploy.md](CloudKit-Schema-Deploy.md)), by the owner on 2026-12-12.
3. **Done: the switch and the way in.** `HouseholdBuild.isSwitchedOn` and `catchesUpInPerson` are `true`. `HouseholdRuntime`
   makes the carrier and the refresher and takes the process's one keeper; `FernletStore+Household.swift` reports opening,
   leaving, decoy, age pause and account to them.
4. **Left, and not needed for what is shipped: the app delegate's remote-notification method.** Without it a household pulls
   nothing in the background. It would come with a wall of its own (no data before any store, key or request unless Fernlet is
   in front), and with registering if a test showed it is needed. Two spellings would then leave
   `NoTrackingBoundaryTests.spellingsNowhere`.
5. **Done: the policy** (effective 2026-12-17) and the app's copy of it. [No-Tracking-Wall.md](No-Tracking-Wall.md) and
   [PrivacyWipeCoverage.md](PrivacyWipeCoverage.md) were corrected after it.
6. **Done: the household suites on a gated line of the S3 wall workflow** ("Households, everything else"), but for
   `HouseholdRefresherSendingTests`. Left: `HouseholdUnitFrozenBytesTests` runs there under its old name, not yet among the
   goldens under its golden name.
