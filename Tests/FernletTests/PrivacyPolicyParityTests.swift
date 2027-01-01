import Foundation
import Testing

/// Pins the privacy-policy triple in sync (Docs/Release-Process.md §2.3): the in-app copy
/// (`Fernlet/PrivacyPolicyView.swift`), the canonical document (`Docs/Privacy-Policy.md`), and
/// the hosted page (`Site/privacy/index.html`) must carry the same effective date and the same
/// load-bearing substance.
///
/// House style of the grep-wall suites: reads the three files from the repo tree anchored at
/// `#filePath`. The substance markers are deliberately few and deliberately the perpetual-promise
/// clauses — the exact section where a copy silently drifting apart matters most (this suite
/// exists because the in-app copy once shipped without the verifiability paragraph the other two
/// copies gained).
struct PrivacyPolicyParityTests {
    /// The three copies Release-Process.md §2.3 requires to match, repo-root-relative.
    private static let copies = [
        "App/Fernlet/PrivacyPolicyView.swift",
        "Docs/Privacy-Policy.md",
        "Site/privacy/index.html"
    ]

    /// Substance markers every copy must contain: the perpetual-promise clauses, the
    /// verifiability pointer added 2026-08-09, and the manual-plan-exchange disclosure added
    /// 2026-08-12. Chosen as exact phrases that survive each format's markup (Swift string
    /// literal, Markdown, HTML).
    ///
    /// The plan-exchange marker is here because that disclosure is the only one describing data
    /// the user can hand to a third party — it landed in the canonical document alone and sat
    /// out of sync in the other two copies until it was caught, which is exactly the drift this
    /// suite exists to prevent.
    ///
    /// The report-sharing marker (added 2026-08-19, finding L21) pins the same kind of disclosure
    /// for the other user-to-user flow: a moderation report is not device-local and not anonymous —
    /// it is signed and relayed to friends met in person, the reported maker among them — and all
    /// three copies previously said only that "moderation actions take effect on-device".
    ///
    /// The away-hearts marker (added 2026-08-19, finding I32) pins the one exception to "friend
    /// features are in-person only": the opt-in setting leaves sealed hearts in the developer's
    /// CloudKit PUBLIC database, deletable only by the sending device and with no server-side
    /// expiry. All three copies previously said friend activity stays device-to-device, full stop.
    ///
    /// The two markers added 2026-08-20 pin the corrections that closed the largest accuracy gap
    /// this document has had. All three copies previously said Fernlet wrote "only the workouts you
    /// log" and "never" wrote period data, and that the export "excludes the encrypted sealed
    /// categories". Both were false: `HealthKitService` also writes cycle samples, sexual activity,
    /// mindful minutes, and height/body mass (each behind its own Apple permission prompt), and
    /// `DataExportBuilder` deliberately includes journal text because the export sits behind a
    /// fresh biometric check. Nothing in the app changed — the prose was wrong — but a policy that
    /// under-describes what the app writes to Apple Health is exactly the kind of error that only
    /// gets caught by pinning it, because every copy was consistently wrong and the parity check
    /// was therefore green. `cervical mucus quality` pins the write list; the journal phrase pins
    /// the export's contents.
    /// The background-continuation marker (added 2026-09-18, network migration P8 item 7, plan
    /// §17.3) pins the sentence that says a live in-person session may keep running for a while
    /// after the app leaves the screen — that it uses the local network and battery, and that iOS
    /// may refuse or end it. It is the first thing the friend features do while the person is not
    /// looking at them, so a copy that drifts out of sync on this one is a copy that under-describes
    /// what the app does in the background.
    ///
    /// The nine markers added 2026-09-24 pin the disclosures of the 2026-09-23 owner-decisions round.
    /// Several of them replaced text that was false in all three copies at once, the same trap as the
    /// 2026-08-20 pair — a parity check stays green over a policy that is consistently wrong:
    /// - `Nothing Fernlet reads from Apple Health is stored in iCloud` — Health readings had synced in
    ///   the day records while the policy said Health data was used only on the device;
    /// - `Share with Health` — every write is gated on Fernlet's own switch (a logged workout used to
    ///   be written with it off);
    /// - `never leave this device in any form` — sensitive (Tier-2) memories had synced in plaintext
    ///   while the policy placed them in the sealed store;
    /// - `Core memories never hold your journal text` — a memory had kept a 120-character excerpt;
    /// - `Apple's Vision framework` — the on-device photo reads for food logging ("never analyzed"
    ///   was wrong);
    /// - `through Apple's Messages service` — the iMessage app's cards, the one route by which the
    ///   user hands an item to people who are not in the room;
    /// - `Data from Open Food Facts (ODbL)` — the barcode lookup's new destination and its licence;
    /// - `right after the age check` — intimacy tracking is on by default for users 16+ ("hidden and
    ///   off by default" was wrong), with the onboarding choice;
    /// - `how long is left` — the shop pause, whose record survives Delete Everything.
    ///
    /// The two markers added in the 2026-09-24 round pin its two disclosures:
    /// - `never synced to iCloud, never shown to friends` — the companion's feelings, worked out on the
    ///   device and never saved, synced, shown to friends or exported (six of them reach the Home Screen
    ///   widget through the file it shares with the app, which Delete Everything removes);
    /// - `if you made it in parts` — a recipe made in parts carries the name of each part in a Messages card.
    ///
    /// The marker added 2026-09-30 (period-data design, §10.5) pins the correction of a sentence that
    /// became false in all three copies at once: the journal, period-data and intimate-log backups
    /// "require Fernlet's app lock". Since the no-passcode Private tab they work either way.
    ///
    /// The four markers added 2026-10-20 (workout round 2; every passage approved by the owner as written on
    /// 2026-12-01) pin its disclosures:
    /// - `Heart rate during workouts` (`during cardio` until 2026-12-20) — the opt-in live heart rate, the first
    ///   Health read that happens during a workout;
    /// - `holds the readings in memory only` — a reading is never saved, synced or exported, and
    ///   Fernlet writes no heart-rate value (`GuidedZones.swift`); a copy that drifted here would
    ///   under-describe a sensor read;
    /// - `Easy, Good or Tough`, and `how a lift's last rep went` (2026-12-22) — the stored workout details:
    ///   per-set weights, warm-up sets, the effort and last-rep answers and the override reason, pain among them (`ExerciseResult`);
    /// - `Workout suggestions.` — sleep, resting heart rate and heart-rate variability shape the
    ///   planner's readiness, the stalled-lift check and the heart-rate zones, on the device.
    ///
    /// The seven markers added 2026-10-24 (World build step 5c; the owner approved the "Location and the
    /// map" paragraph and the added sentence word for word) pin what the map keeps and who sees it:
    /// - `cells about 35 m across` — the fog is a coarse record, on this iPhone only;
    /// - `only during a walk you started or a guided run, walk or ride outdoors` — the only times location runs in
    ///   the background (with the optional mapping); the guided part joined it 2026-12-20;
    /// - `it never receives your map history or the lines of your walks and workouts` — Apple Maps gets the area on screen, nothing kept;
    /// - `keeps a rolling 30-day timeline of the places` — Where you've been;
    /// - `which holds only a visit count, never dates` — Places you return to;
    /// - `so Home can gently suggest a place you haven't visited in a while`, `apart from that small summary for Home`
    ///   — the quiet-place card's on-device summary (#225, 2026-11-29);
    /// - `so it isn't lost if Fernlet closes` — the walk (2026-11-30) or guided workout in progress kept until it is
    ///   logged;
    /// - `Fernlet keeps a few records of your time with friends`, `until you delete them, even after Delete Everything.` — the social-ledger
    ///   line (owner-approved word for word, 2026-11-30): what stays on this iPhone, what syncs, and the photo wall
    ///   that outlasts Delete Everything;
    /// - `therapists are never named for you` — the allowlist's refusal (reworded in round 7, below);
    /// - `so the photo can sit on your map` — a solo photo's place, never at a refused place.
    ///
    /// The two markers added in World build round 5 (owner-approved the same day, word for word) pin:
    /// - `anywhere else, it keeps no place` — a solo photo keeps its place only at the everyday places;
    /// - `its own word for the kind of building to draw, such as café or gym, never Apple's name or details` and
    ///   `by that reference, when you look at your places or your map` — the Apple Maps lookups and what a place
    ///   you return to keeps of Apple's answer (reworded with the place buildings, owner-approved word for word,
    ///   2026-12-02; before that `keeps only Apple's reference to it, never its details`).
    ///
    /// The four markers added in World build round 6 (both additions owner-approved word for word) pin:
    /// - `Any other place is kept only if you add it yourself` — a place outside the allowlist is kept only
    ///   when the person adds it (round 6's `unless you add one yourself`, reworded in round 7, below);
    /// - `You can put a photo on the map yourself.` — a solo photo with no place, placed by hand;
    /// - `If you mark a place as your home (up to two) or as a hotel you stay at` — homes and hotels are kept;
    /// - `it stays until you remove it in Settings › Home map` — and where they go away.
    ///
    /// World build round 7 (owner-approved word for word, 2026-10-26, with "Remember this place" anywhere)
    /// rewords the allowlist sentence: `By itself, Fernlet keeps only everyday places` pins that Fernlet
    /// keeps nothing else on its own, and the two markers above now read the new wording.
    ///
    /// The three markers added in World build round 6b (both owner-approved word for word, 2026-10-25) pin:
    /// - `encrypted on this iPhone only and never in a backup, to uncover the map around it` — the homes
    ///   sentence's approved rewording (homes and hotels live in the map's device file, never in a backup);
    /// - `If you add the map widget, Fernlet gives it a picture of the map around you` — the map widget
    ///   (Q36): marked places and saved trails reach the widget, on this iPhone only and never in a backup;
    /// - `the widget's copy is deleted whenever you delete your map history` — and it goes with the history.
    ///
    /// The two markers added with W-09 (i) (owner, 2026-10-26: "Change that to while fernlet is open"; a
    /// verbatim swap of "while the map is open" in both sentences) pin when places are noted and looked up:
    /// - `collected while Fernlet is open` — Where you've been's timeline, a panel or sheet over the map or not;
    /// - `only while Fernlet is open` — the Apple Maps lookup.
    ///
    /// The marker added when the World build readied for main (owner, 2026-10-26, option (a): "like
    /// your journal" goes, word for word in all three copies) pins how the places are kept:
    /// - `All of this is encrypted on this iPhone only: never synced` — Where you've been, Places you
    ///   return to and solo photos' places.
    ///
    /// The three markers added with car and bike detection (round 7; the Motion sentence approved by the
    /// owner 2026-10-25, "Approve both", and the background sentence's replacement 2026-10-26, both word
    /// for word) pin what driving and cycling detection do:
    /// - `you're driving or riding, the road you take` — background mapping traces a detected drive or bike
    ///   ride in full ("or riding" added with Refinements group 19, approved 2026-10-29), so the
    ///   background sentence no longer says "low-power" (that sentence's first half stays pinned);
    /// - `If you turn on background mapping or Log my bike` — Motion & Fitness is read only behind one of those
    ///   two switches (background mapping joined it 2026-11-09, with the owner's approved Motion permission text);
    /// - `never keeps the motion data itself` — bike rides log as exercise, and the motion data is never kept.
    ///
    /// The two markers added 2026-11-09 (trips that keep tracking; the clause and the motion sentence approved by
    /// the owner as written on 2026-12-01) pin what background mapping now also does:
    /// - `to notice a trip starting` — it asks iOS to tell it when the person leaves a place, then checks for a
    ///   couple of minutes (the leaving fence and its listen);
    /// - `so your trips map properly` — why it reads motion data at all.
    ///
    /// The marker added 2026-11-20 (following a walk in the background, owner's pick A; approved by the owner as
    /// written on 2026-12-01) pins that the check after leaving a place goes on following a walk it finds:
    /// `it keeps following your walk`.
    ///
    /// The marker added 2026-11-21 (approved by the owner as written on 2026-12-01) pins that the same check runs
    /// when Fernlet is closed while the person is on the move (the listen on leaving the front):
    /// `It checks the same way when you close Fernlet`.
    ///
    /// The two markers added 2026-11-20 (the tracker diary; approved by the owner as written on 2026-12-01) pin
    /// that it is opt-in and holds no places.
    ///
    /// The two markers added 2026-11-20 (subway hops; both sentences approved by the owner as written on
    /// 2026-12-01) pin that a ride with no GPS is kept as a straight dotted line worked out from the gap and the
    /// motion data, and that a tap on one asks Apple Maps for its stations.
    ///
    /// The owner's review sitting of 2026-12-01 approved, as written, every passage that was still a draft or had
    /// no approval on record (the account is the maintainer note in `Docs/Privacy-Policy.md`), and changed one:
    /// the travel-day sentence names the day beside the city, so its marker reads `only the city and the day`.
    ///
    /// The two markers added 2026-11-15 (hotel check-in) pin the drive-end lookup: Apple Maps is asked what is
    /// nearby when a drive ends, and only that location is sent.
    ///
    /// The two markers added 2026-12-02 (Log meal's usual meals lean toward where you are; the owner chose
    /// option A that day, with the wording as proposed on the review page) pin what a meal logged at a known
    /// place keeps: its name with that place, and no time or day.
    ///
    /// The markers added 2026-12-20 (watch plan step 7; every passage approved by the owner that day) pin what
    /// guided workouts do since the watch work, beside the four reworded above:
    /// - `how long you rested`, `none of them is in your data export` — the rests, pauses and answers a workout saves;
    /// - `a higher one Fernlet learns from your hard cardio`, `a mark on a lift where your heart rate stayed high` and
    ///   `never in your phone's device backup` — what is kept from the readings, and where
    ///   (`DeviceHealthResidueStore`);
    /// - `you can undo it` — a raised maximum is told and can be taken back;
    /// - `with their distance, climb, pauses and energy` — what a workout in Apple Health carries;
    /// - `When you open a workout's route, that area is the one the route covers` — Apple Maps and an old route;
    /// - `delete one route from its workout in Move`, `never syncs and never goes to Apple Health` — a route's way
    ///   out, and where it never goes.
    private static let substanceMarkers = [
        // On Apple Watch (2026-12-21, watch plan steps 7, 10 and 10b; owner-approved word for word): what goes
        // between the iPhone and the watch, what the watch does with location, when a route leaves it, and what of the map goes to it and for how long.
        "They talk directly to each other, not through us",
        "A workout you finish without your iPhone stays on the watch until your iPhone has saved it",
        "is deleted from the watch once your iPhone has it",
        "and to guide you back to the start if you ask",
        "apart from the part of your map near you that goes to your Apple Watch if you use Fernlet there",
        "your iPhone sends the watch the part of your map near you, with your worn paths there",
        "The watch keeps it only while Fernlet is open or the workout runs",
        "Outside a workout, the watch uses your location only to show where you are on the map, to ask your iPhone for the part near you, and to notice when you leave a place, and keeps none of it",
        // The watch's faces, cards and Today page (2026-12-22, watch plan step 11, pick L; owner-approved word for word):
        // the list the iPhone sends, what is logged on the watch and when it leaves it, and what never goes there.
        "For the watch face, the Smart Stack and the Today page, your iPhone also sends the watch your companion's name, look and how it's doing, today's water, whether today is a rest day, your bedtime and wake-up time, and how Fernlet addresses you; the watch keeps only the latest.",
        "Water, a feeling or a breathing session you log on the watch goes to your iPhone and is removed from the watch once your iPhone has it.",
        "Grounding is never recorded, and your cycle, intimacy log, journal text, calories and body weight are never sent to the watch.",
        // §3, the one exception to the companion's settings staying on the iPhone (owner, 2026-12-22).
        "never synced, though your bedtime and wake-up time also go to your Apple Watch if you use Fernlet there",
        // Households (2026-12-17, the switch-on; owner-approved word for word): sealed sync, in person only,
        // what stays after leaving, and the nearby-tools line.
        "sealed on your device first so that only the household can open them",
        "These pass only when you are together, device to device",
        "which devices near it belong to the same one",
        "they stay with the household with your name on them",
        // Companion looks in a household (2026-12-18, owner-approved): the sealed list names them, and so does
        // the line on what joining shares.
        "and how your companion looks",
        "Joining shares only your name and how your companion looks",
        // World Friends (2026-10-31): what the tap sends before both say yes, and that the rings tell.
        "only short-lived random codes",
        "can tell you use Fernlet",
        "iOS may refuse or end it at any time",
        "never retroactively repurposed",
        "The no-collection guarantee does not expire",
        "requires your fresh, affirmative consent",
        "verifiability statement",
        "Docs/Verifiability.md",
        "Manual plan exchange",
        "signed record of that report",
        "Deliver hearts later",
        "cervical mucus quality",
        "includes your journal entries",
        "Nothing Fernlet reads from Apple Health is stored in iCloud",
        "Share with Health",
        "never leave this device in any form",
        "Core memories never hold your journal text",
        "Apple's Vision framework",
        "through Apple's Messages service",
        "Data from Open Food Facts (ODbL)",
        "right after the age check",
        "how long is left",
        "never synced to iCloud, never shown to friends",
        "if you made it in parts",
        "work with or without a Fernlet passcode",
        "Heart rate during workouts",
        "holds the readings in memory only",
        "how a lift's last rep went",
        "Easy, Good or Tough",
        "Workout suggestions.",
        "cells about 35 m across",
        "only during a walk you started or a guided run, walk or ride outdoors",
        "it never receives your map history or the lines of your walks and workouts",
        "keeps a rolling 30-day timeline of the places",
        "which holds only a visit count, never dates",
        "so Home can gently suggest a place you haven't visited in a while",
        "apart from that small summary for Home",
        "so it isn't lost if Fernlet closes",
        // Guided workouts since the watch work (2026-12-20, owner-approved).
        "how long you rested",
        "none of them is in your data export",
        "a higher one Fernlet learns from your hard cardio",
        "a mark on a lift where your heart rate stayed high",
        "never in your phone's device backup",
        "you can undo it",
        "with their distance, climb, pauses and energy",
        "When you open a workout's route, that area is the one the route covers",
        "delete one route from its workout in Move",
        "never syncs and never goes to Apple Health",
        "Fernlet keeps a few records of your time with friends",
        "until you delete them, even after Delete Everything.",
        "therapists are never named for you",
        "so the photo can sit on your map",
        "anywhere else, it keeps no place",
        "its own word for the kind of building to draw, such as café or gym, never Apple's name or details",
        "by that reference, when you look at your places or your map",
        "Any other place is kept only if you add it yourself",
        "By itself, Fernlet keeps only everyday places",
        "You can put a photo on the map yourself.",
        "If you mark a place as your home (up to two) or as a hotel you stay at",
        "it stays until you remove it in Settings › Home map",
        "encrypted on this iPhone only and never in a backup, to uncover the map around it",
        "If you add the map widget, Fernlet gives it a picture of the map around you",
        "the widget's copy is deleted whenever you delete your map history",
        "collected while Fernlet is open",
        "only while Fernlet is open",
        "All of this is encrypted on this iPhone only: never synced",
        "you're driving or riding, the road you take",
        "If you turn on background mapping or Log my bike",
        "never keeps the motion data itself",
        "to notice a trip starting",
        // Following a walk in the background (2026-11-20; owner-approved as written, 2026-12-01).
        "it keeps following your walk",
        // The check on leaving Fernlet while moving (2026-11-21; owner-approved as written, 2026-12-01).
        "It checks the same way when you close Fernlet while you're on the move",
        // Subway hops (2026-11-20; both owner-approved as written, 2026-12-01).
        "kept as a straight dotted line between where the GPS stopped",
        "asks Apple Maps for the stations near its two ends",
        // Add a place (2027-01-01, owner-approved word for word): the one search that sends Apple typed words.
        "the words you type go to Apple Maps when you tap Search, along with the area the map on that screen is showing",
        "Fernlet keeps only the name you give the place and where its pin is",
        // The tracker diary (2026-11-20; owner-approved as written, 2026-12-01).
        "If you turn on the tracker diary in Settings",
        "with no places in it",
        "so your trips map properly",
        // Car signals (2026-11-09; owner-approved as written, 2026-12-01): what the car book keeps of the Bluetooth
        // devices seen on drives.
        "scrambled tag for each",
        // Road trip mode (2026-11-10, owner-approved word for word): what a trip shares, with whom, and the map's one
        // exception to "never shared with friends".
        "the road you drove together and the photos you took on the trip",
        "Each person gets only the stretch they were there for",
        "(apart from a road trip's road, below)",
        // Hotel check-in (2026-11-15, owner's request): the drive-end Apple Maps lookup and what it sends.
        "When a drive ends, Fernlet asks Apple Maps which places are nearby",
        "only that location is sent, with nothing about you attached",
        // Arrival offers (2026-11-27, owner's pick N6-A): both lookups' new purposes, word for word.
        "logging a meal at a restaurant or starting a workout at a gym",
        "or to offer a meal or a workout where you've stopped",
        // Travel-day memories (2026-11-15; owner-approved 2026-12-01 with the day named): the one travel fact that
        // may reach the AI, a city and its day, on the iPhone only.
        "Sprout's memory can note which city you travelled to",
        "only the city and the day, never the airport, times or where you were",
        // SEC-L29 (2026-11-15, owner's option c of 2026-11-13; wording owner-approved as written, 2026-12-01): the
        // recipe radio shows a name only to kept friends unless the person turns on the opt-in.
        "nearby phones see your name only if they belong to friends you added",
        "(Nearby friends, off by default)",
        // Release review policy pass (2026-11-19, both sentences owner-approved word for word that day): the map
        // record marks ground only driven past, and a calendar flight needs a confirmed trip.
        "the ground you only drove or rode past",
        "counts as yours only once Fernlet sees you take it or you add it yourself",
        // Reading a shared Instagram or TikTok post (2026-11-30, the paragraph approved by the owner as drafted
        // that day): that the site is asked, once, and what it sees.
        "Reading a post you share from Instagram or TikTok",
        "The site sees your internet address and which post was asked for",
        "Fernlet never does this in the background",
        "Apple may collect which languages were used and that Fernlet asked, but not the text.",
        // Meals kept with a known place (2026-12-02, owner's option A; the wording as proposed on the review page).
        "it keeps the meal's name with that place so it can offer the meal there again",
        "It keeps no time or day with it",
        // Place buildings (2026-12-02, owner-approved word for word): the workouts noted at a gym or workout space.
        "it keeps which workout it was, so the map can pick that place's building",
        // Coaches (2026-12-27, owner-approved): the one pairing key in iCloud Keychain, when a new iPhone knows the
        // coach, the name pairing sends, and the coach's name in a planned workout's notes.
        "Unlike the keys for friends, this key is stored in iCloud Keychain.",
        "if your coach list comes over too, in a device backup",
        "only the name you go by nearby in Fernlet",
        "Their notes also say your coach's name.",
        // Downloaded maps (2026-12-27, owner-approved word for word): when they are fetched, what the host sees and
        // could work out, that request logs stay off, that no record is kept, and how long the maps stay.
        "Fernlet has no backend that holds your data.",
        "It holds only maps, and nothing about you",
        "Downloaded maps (off unless you choose them).",
        // When they download, checked against `FernletStore+MapRegions` (owner-approved word for word, 2026-12-30).
        "around your home or a hotel you've marked, where your flights and trips are going, including flights found in your calendar, and around you and ahead of you on a drive.",
        "the request carries no name, account, device identifier or location",
        "It could still be worked out.",
        "an area about 550 km from north to south",
        // The Apple Watch's trail maps (2027-01-01, owner-approved word for word; behind WatchTopoFeature): what a
        // square holds and when it is asked for, the added places, how large a square is and what its folder shows,
        // and what the watch is sent.
        "your iPhone downloads trail maps for it in the same way: map squares with land heights, trails, park edges, water and peaks",
        "for those places, a little around each, and any place you add in Settings",
        "The places you add for trail maps are kept in a list on this iPhone only. It is never synced or backed up, and deleting your maps deletes it.",
        "or about 110 km for a trail map",
        "those records would also show that an internet address uses Fernlet with an Apple Watch",
        "If your iPhone has a trail map of that ground, it sends the part near you as well.",
        "We keep detailed request logs switched off.",
        "With it off, Fernlet uses its standard maps and asks Cloudflare for nothing.",
        "keep a record of who downloads which maps.",
        "Maps you download stay on your iPhone until you delete them or use"
    ]

    /// Loads each copy's text, keyed by its repo-relative path.
    private func loadCopies() throws -> [(path: String, text: String)] {
        let repoRoot = RepoRoot.url
        return try Self.copies.map { path in
            (path, try String(contentsOf: repoRoot.appendingPathComponent(path), encoding: .utf8))
        }
    }

    // MARK: Proves all three copies carry the effective date declared by the in-app view (the
    // "same effective date" half of Release-Process.md §2.3).
    @Test func effectiveDateMatchesAcrossAllThreeCopies() throws {
        let texts = try loadCopies()
        let swiftSource = try #require(texts.first { $0.path.hasSuffix(".swift") }).text
        // The in-app declaration is the reference: `private static let effectiveDate = "…"`.
        let marker = "effectiveDate = \""
        let start = try #require(swiftSource.range(of: marker)?.upperBound,
                                 "could not find the effectiveDate declaration in PrivacyPolicyView.swift")
        let end = try #require(swiftSource[start...].firstIndex(of: "\""))
        let date = String(swiftSource[start..<end])
        #expect(!date.isEmpty)
        for (path, text) in texts {
            #expect(text.contains(date), "\(path) does not carry effective date \(date)")
        }
    }

    // MARK: Proves all three copies carry the perpetual-promise substance, including the
    // verifiability paragraph (the "same substance" half of Release-Process.md §2.3).
    @Test func perpetualPromiseSubstanceExistsInAllThreeCopies() throws {
        for (path, text) in try loadCopies() {
            // The Swift copy is read comment-stripped: a marker satisfied by a `//` line explaining
            // the clause would be a green wall over a policy that no longer says it. The Markdown
            // and the HTML are prose end to end, so they are read whole.
            let policy = path.hasSuffix(".swift") ? MeshRoutedSourceScan.codeOnly(text) : text
            for marker in Self.substanceMarkers {
                #expect(policy.contains(marker), "\(path) is missing the clause: \(marker)")
            }
        }
    }
}
