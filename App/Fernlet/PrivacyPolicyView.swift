//
//  PrivacyPolicyView.swift
//  Fernlet
//
//  In-app Privacy Policy screen (App Store submission blocker A1). Renders the policy text — the
//  same substance as Docs/Privacy-Policy.md — in the app's voice and type system. The identical
//  text must also be hosted at a public URL (Site/privacy/index.html) and entered in App Store
//  Connect; keep all three in sync.
//
//  Copy finalized 2026-07-19; revised 2026-08-09 (perpetual no-retroactive-use commitments in
//  "Changes"); revised 2026-08-11 (the opt-in encrypted backup for your own meal / recipe /
//  progress photos, which qualifies the previously unconditional "photos are never uploaded to
//  CloudKit"); revised 2026-08-12 (2026-08-10/11 security-hardening round: hard SE-binding of the
//  sealed store — unrecoverable off-device without the opt-in encrypted backup; default
//  device-backup exclusion of local data files; duress PIN with decoy / silent-wipe /
//  recovery-lock responses; journal text removed from the plaintext-sync claim; no-backdoor
//  statement; intimacy age gate corrected to 16+ to match the shipped gate); revised 2026-08-12
//  again (manual plan exchange: the opt-in clipboard export of a training summary to an outside
//  assistant — the one place a user can deliberately hand their data to an AI Fernlet has no
//  relationship with); revised 2026-09-24 (the 2026-09-23 owner-decisions round — the full account
//  is the maintainer note in Docs/Privacy-Policy.md: Core memory never holds journal text; sensitive
//  (Tier-2) memories never leave the device and their encrypted backup is retired; nothing read from
//  Apple Health is stored in iCloud by Fernlet, the read list is completed, and writes need
//  Fernlet's own switches on; the synced friends list and session log are named; on-device photo
//  analysis for food logging is disclosed; the iMessage app, the Open Food Facts barcode lookup and
//  the shop pause are added; intimacy tracking is on by default for users 16+, with an onboarding
//  choice; and two drifts from the source are closed — the plan-exchange paragraph, and the duress
//  wipe's off-device ciphertext, which this copy still said would "age out"); revised again 2026-09-24
//  (the 2026-09-24 round: your companion's feelings in "Apple Health (HealthKit)" — worked out on the
//  device, never saved, synced, shown to friends or exported, six of them on the Home Screen widget and none
//  on the Lock Screen — and a recipe made in parts carrying the name of each part in a Messages card);
//  revised 2026-10-20 (workout round 2, published as a draft and approved by the owner as written on
//  2026-12-01: "Apple Health (HealthKit)" names
//  workout suggestions as a use of Health data, adds heart rate to the read list and describes the
//  opt-in live heart rate during guided cardio, held in memory only; "What Fernlet stores on your
//  device" lists the workout details and workout settings — the full account is the maintainer note in
//  Docs/Privacy-Policy.md); revised 2026-10-21 (companion widgets, published as a draft and approved by the
//  owner as written on 2026-12-01: the
//  companion falls asleep after the bedtime wind-down — seven feelings on the Home Screen widget, and
//  asleep, which says nothing about the day, the one feeling the Lock Screen may show); revised 2026-10-25
//  (World build round 6, owner-approved word for word: places the person adds themselves, a solo photo put
//  on the map by hand, and homes and hotels kept encrypted on this iPhone only until removed in Settings › Home map); revised 2026-10-31
//  (airports and flights, owner-approved: "Location and the map" adds what the passport keeps, the Flighty file
//  import and Flights from Calendar; the sealed-backup list adds the passport, and the map's "never … backed up"
//  names the passport's own sealed backup as the one exception — the full account is the maintainer note in
//  Docs/Privacy-Policy.md); revised 2026-11-09 (trips that keep tracking: background mapping asks iOS to
//  tell it when you leave a place, then checks for a couple of minutes, and reads motion data as Log my
//  bike rides does; and, with car signals, notes the Bluetooth audio devices connected during a drive,
//  keeping a scrambled tag for each and the names only of the person's cars — the full account is the
//  maintainer note in Docs/Privacy-Policy.md); revised 2026-11-10 (road trip mode, owner-approved: a road trip shares
//  its road and photos with the people on it, in person only, the stretch each was there for); revised 2026-11-16 (worn paths and frequent roads, owner-approved 2026-11-15 word for word:
//  background mapping also counts how often you pass along each part of the map and when you last did, so the
//  roads you use most show and fade; the widget sentence adds the paths and roads you use most).
//  Revised 2026-11-16 (ferry and train paths, direction approved by the owner as P1; the wording, published as a
//  draft with PR #194, was approved by the owner as written on 2026-11-19, release review finding F7):
//  the motion sentence adds "on a train, bus or boat"; the frequent-roads sentence counts "by road, rail or water"
//  and names railways and ferry crossings; a new sentence keeps each ride until forgotten or the map is cleared.
//  Revised 2026-11-19 (live planes, both passages owner-approved word for word; effective date November 19, 2026):
//  "Live planes nearby (off by default)" sends the map's area, rounded to a 55 km grid, and the internet address
//  to adsb.lol while the map is open; "Airports and flights" keeps a Flighty file's aircraft type and tail number.
//  Revised 2026-11-19 (release review policy pass, no behaviour change; owner-approved word for word that day):
//  "Location and the map" says the record also marks, more lightly, the ground only driven or ridden past, and that
//  Delete map history removes it;
//  "Airports and flights" says a calendar flight counts only once Fernlet sees the
//  person take it or they add it themselves, and otherwise stays planned and is let go (true since PR #202).
//  Revised 2026-11-20 (following a walk in the background, the owner's pick A of 2026-11-21; both published as
//  drafts and approved by the owner as written on 2026-12-01; effective date November 20, 2026): "Location and the map" adds that the check
//  after leaving a place keeps following a walk it finds and stops a few minutes after the person does, and the
//  motion sentence adds walking.
//  Also 2026-11-20 (subway hops, owner's pick of 2026-11-21; both published as drafts and approved by the owner
//  as written on 2026-12-01): "Location and the map" adds that a ride
//  with no GPS is kept as a straight dotted line, worked out from the gap and the motion data, and that tapping one
//  asks Apple Maps for the stations near its two ends.
//  Also 2026-11-20 (the tracker diary, owner's pick of 2026-11-21; published as a draft and approved by the owner
//  as written on 2026-12-01): an off-by-default switch keeps 48 hours of
//  what background mapping did, with no places, encrypted on this iPhone and deleted with the map history.
//  Revised 2026-11-21 (the check on leaving Fernlet while moving; published as a draft and approved by the owner
//  as written on 2026-12-01; effective date November 21, 2026): "Location and the map" adds that background mapping checks the same way when
//  Fernlet is closed while the person is on the move, not only after iOS says they left a place.
//  Revised 2026-11-27 (arrival offers, the owner's pick N6-A of 2026-11-27, both sentences word for word; the
//  effective date stays November 21, 2026): the drive-end sentence names logging a meal at a restaurant and starting
//  a workout at a gym beside checking in at a hotel, and the foreground sentence adds offering a meal or a workout
//  where the person has stopped. Same Apple Maps requests; the full account is the note in Docs/Privacy-Policy.md.
//  Revised 2026-11-29 (the quiet-place card, #225; the owner approved both sentences word for word on
//  2026-11-29; effective date November 29, 2026): Places you return to adds the small on-device summary that
//  Home reads, and the widget sentence says the history stays sealed apart from that summary.
//  Revised 2026-11-30 (a walk saved as it goes; the owner approved the sentence word for word on 2026-11-30; effective
//  date November 30, 2026): "Location and the map" says a walk in progress keeps its line so far until it is logged.
//  Revised 2026-11-30 (the social-ledger line; the owner approved it word for word on 2026-11-30 and kept the
//  effective date): "Friend features" names the records kept about time with friends, which stay on this iPhone,
//  which sync with iCloud sync, and that friends' shared photos ride the device backup and outlast Delete Everything.
//  Revised 2026-11-30 (reading a shared Instagram or TikTok post; the owner approved the paragraph as drafted on
//  2026-11-30; effective date December 1, 2026, the owner's word of that day): "Reading a post you share from Instagram or TikTok" says Fernlet
//  asks the site for the shared post once, what it may fetch, and what the site sees.
//  Revised 2026-12-01 (the owner's review sitting, no behaviour change; the effective date stays December 1, 2026):
//  the owner approved as written every passage that was still a draft or had no approval on record (workout
//  details and settings, the heart-rate passages, workout suggestions, the companion widgets, the recovery code,
//  tapping phones, the name shown when sharing a recipe in person, the trip-start clause, the motion sentence with
//  "walking,", car signals, and the walk, close-while-moving, tracker diary and subway sentences), and the
//  travel-day sentence now ends "only the city and the day, never the airport, times or where you were"; the full
//  account is the maintainer note in Docs/Privacy-Policy.md.
//  Any material change to the policy must update the effective date below AND in Docs/Privacy-Policy.md AND
//  Site/privacy/index.html, and be surfaced in the app per the policy's own terms.
//  Revised 2026-12-01 (wording approved by the owner as written the same day): "Apple Health (HealthKit)" adds
//  the effort rating of a workout to what Fernlet reads; the account is the maintainer note in
//  Docs/Privacy-Policy.md.
//  Revised 2026-12-02 (Log meal's usual meals lean toward where you are; the owner chose option A on 2026-12-02,
//  "go with a. known places are on the map and anyone can see it when opening fernlet", with the wording as
//  proposed to them on the review page; effective date December 2, 2026): "Location and the map" says that a
//  meal logged at a place Fernlet already knows keeps its name with that place, with no time or day, sealed on
//  this iPhone like the rest of the places; the account is the maintainer note in Docs/Privacy-Policy.md.
//  Revised 2026-12-02 (place buildings; both sentences approved by the owner word for word that day; effective
//  date unchanged): "Location and the map" says that a kept place to eat or gym also keeps Fernlet's own word for
//  its building, and that a workout logged at a remembered gym or a workout space is kept with it; the account is
//  the maintainer note in Docs/Privacy-Policy.md.
//  Revised 2026-12-02 (recipe translation; the paragraph approved by the owner as drafted that day; effective date
//  unchanged): "Artificial intelligence" says that a recipe in another language can be translated by Apple's
//  translation on the iPhone, that its text stays there, and what Apple may collect.
//  Revised 2026-12-11 (rowing distance; the sentence approved by the owner word for word that day; effective date
//  unchanged): "Apple Health (HealthKit)" says that Apple Health asks once about a kind of workout data a later
//  version adds; the account is the maintainer note in Docs/Privacy-Policy.md.
//  Revised 2026-12-11 (phones tapped together also meet on Friends nearby; approved by the owner as written the
//  same day; effective date December 11, 2026): "Meeting someone new by tapping phones" names Friends nearby
//  beside Home; the account is the maintainer note in Docs/Privacy-Policy.md.
//  Revised 2026-12-12 (sharing a finished workout; wording approved by the owner that day; effective date December 12, 2026): "Friend features" says
//  the iMessage app also lists workouts finished in the last two weeks, what a workout card carries, and that a
//  workout can be shared in person; the account is the maintainer note in Docs/Privacy-Policy.md.
//  Revised 2026-12-12 (meal photos read by the on-device model; the sentences approved by the owner word for word
//  that day; effective date December 12, 2026): "Photos" says that on iOS 27 and later Apple's on-device model may
//  read the one meal photo a person asks about, with the name they typed; the account is the maintainer note in
//  Docs/Privacy-Policy.md.
//  Revised 2026-12-14 (the place as a hint for a meal photo; the sentence approved by the owner word for word that
//  day; effective date unchanged): "Photos" says a known place's or a just-arrived-at restaurant's name and up to
//  five meals logged there may go with the photo to the on-device model; the account is the maintainer note in
//  Docs/Privacy-Policy.md.
//  Revised 2026-12-17 (households switched on; every sentence approved by the owner; effective date December 17,
//  2026): "Who controls your data" names a household's sharing, the friend section is retitled and its exception
//  names two, and "Living together: households" carries the approved passage and the line on what stays with the
//  household; the account is the maintainer note in Docs/Privacy-Policy.md.
//  Revised 2026-12-18 (companion looks in a household; the words approved by the owner; effective date December 18,
//  2026): the list of what a household syncs ends with "and how your companion looks", and the line on what joining
//  shares names a person's name and companion; the account is the maintainer note in Docs/Privacy-Policy.md.
//  Revised 2026-12-20 (guided workouts outdoors, heart rate while lifting and the little kept from it; every
//  passage approved by the owner; effective date December 20, 2026, to be reset to the release day before the
//  merge): the workout details and settings, what is read from and written to Apple Health, the heart-rate
//  passage, the workout suggestions and the map passage say what guided workouts now read, keep and follow
//  outdoors; the account is the maintainer note in Docs/Privacy-Policy.md.
//  Revised 2026-12-21 (the Apple Watch app: its workouts, location and map; the passages and their place approved by the
//  owner that day; effective date unchanged): "What Fernlet stores on your device" ends with "On Apple Watch"; the
//  account is the maintainer note in Docs/Privacy-Policy.md.
//  Revised 2026-12-22 (the watch's faces, cards and Today page; the three sentences approved by the owner on 2026-12-21;
//  effective date unchanged): "On Apple Watch" ends with what goes to the watch for them and what comes back.
//  Revised 2026-12-22 ("How was the last rep?" in place of a lift's Easy, Good or Tough; the words approved by the
//  owner that day; effective date unchanged): the workout details name the answer; the account is the maintainer note in
//  Docs/Privacy-Policy.md.
//  2026-12-23: the effective date is December 23, 2026, the day the Apple Watch work goes in for v1 (the owner's word
//  that day). No passage changed.
//  Revised 2026-12-23 (a scanned barcode is looked up without a tap, the owner's request; wording approved by the
//  owner that day; effective date December 23, 2026): "Looking up a barcode" no longer says one tap per lookup, never automatically.
//  Revised 2026-12-27 (pairing with a coach in person, still switched off; the passage approved by the owner, with the
//  owner's changes of that day; effective date unchanged): "Who controls your data" names pairing with a coach, and
//  "Friend features and households" gains "Coaches." before "Location and the map"; the account is the maintainer note
//  in Docs/Privacy-Policy.md.
//  Revised 2026-12-27 (downloaded maps, off unless chosen; the wording approved by the owner that day; effective date
//  unchanged until it is reset to the release day just before the merge): "Downloaded maps" after "Live planes nearby",
//  and what the first, "What we do not do" and retention passages say of them; the account is the maintainer note in Docs/Privacy-Policy.md.
//  Revised 2027-01-01 (Add a place for the Apple Watch's trail maps, still switched off; the sentence approved by the
//  owner that day; effective date unchanged): "Location and the map" says that a search for a place to add sends
//  Apple Maps the words typed and the area on that screen; the account is the maintainer note in Docs/Privacy-Policy.md.
//  Revised 2027-01-01 (the Apple Watch's trail maps, still switched off; the four passages approved by the owner that
//  day, "Yes to all the policy drafts, put them in"; effective date unchanged): "Downloaded maps" says what a trail map
//  holds, that the places you add stay in a list on this iPhone, and that a trail map's square is about 110 km; "On
//  Apple Watch" says the iPhone sends the part near you; the account is the maintainer note in Docs/Privacy-Policy.md.
//

import SwiftUI
import FernletUI

/// The in-app Privacy Policy screen: the full policy text rendered in Fernlet's type system.
///
/// Pushed from ``SettingsSheet`` via `SettingsRoute.privacyPolicy`. The copy is a static string
/// parsed into `PolicyBlock`s by `PolicyMarkdown` at render time — no web view, no network — and
/// must stay in lockstep with `Docs/Privacy-Policy.md` and the publicly hosted copy
/// (`Site/privacy/index.html`) entered in App Store Connect. Any material change updates the
/// effective date in all three places (`FernletTests/PrivacyPolicyParityTests` pins the sync).
struct PrivacyPolicyView: View {
    // MARK: - Publication facts (keep in lockstep with Docs/Privacy-Policy.md)
    private static let developerName = "Michael Bowman Olay"
    private static let supportEmail: String? = "fernletapp@gmail.com"
    private static let effectiveDate = "December 23, 2026"

    private static var contactClause: String {
        if let supportEmail { return "contact \(supportEmail)" }
        return "contact the developer, \(developerName)"
    }

    var body: some View {
        ScrollView {
            // One framed card per section (`b3-privacy-policy`): the title's card, then a card per
            // "##" header with everything under it. The words are the policy's, unchanged.
            VStack(alignment: .leading, spacing: 14) {
                ForEach(Array(Self.sections.enumerated()), id: \.offset) { _, section in
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(Array(section.enumerated()), id: \.offset) { _, block in
                            block.view
                        }
                    }
                    .settingsCard()
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 30)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .fernletPageBackground()
        // A page in the Settings panel: the plate carries the title and Back.
        .fernletPushedPage("Privacy Policy")
    }

    /// The parsed policy cut into sections: a new section starts at every header (`##`), and the
    /// blocks before the first header (the title and its preamble) are the first. Bounded by the
    /// block count; no block is dropped or reordered.
    private static var sections: [[PolicyBlock]] {
        var result: [[PolicyBlock]] = []
        for block in blocks {
            if case .header = block, !(result.last?.isEmpty ?? true) {
                result.append([block])
            } else if result.isEmpty {
                result.append([block])
            } else {
                result[result.count - 1].append(block)
            }
        }
        return result
    }

    // MARK: - Content (display copy)

    private static var blocks: [PolicyBlock] { PolicyMarkdown.parse(policyText) }

    private static let policyText = """
    # Fernlet Privacy Policy

    Last updated: \(effectiveDate)

    ## The short version
    Fernlet is a private, gentle self-care companion. It is built privacy-first, on-device by design. We do not run servers that collect your health data, we do not sell or share your data, we use no advertising or third-party tracking, and we never do face recognition. Most of what you log never leaves your phone. The parts that can be backed up go to *your own* iCloud account, not to us, and the most sensitive parts are encrypted on your device first so that not even Apple can read them.

    ## Who controls your data
    Fernlet has no backend that holds your data. Your data lives in three places, all under your control: on your device (the default home for nearly everything), your personal iCloud account (only if you turn on sync, encrypted backup or a household's sharing, or pair with a coach — this is Apple's infrastructure tied to your Apple ID, not ours), and directly between phones in person (for the optional friend features and coaches, which work only when two people are physically near each other). If you choose Download maps, the map files come from storage we rent. It holds only maps, and nothing about you (see Friend features). When you choose to send a recipe or a workout in Messages, that copy goes to the people you send it to (see Friend features). \(developerName) does not receive, store, or have access to your health information, journal entries, photos, memories, cycle data, friend list, or location.

    ## What Fernlet stores on your device
    Almost everything: the health and activity you log (meals and nutrition, workouts, hydration, hygiene, sleep, and your daily wellbeing score); journal entries and the gentle reflections drawn from them; short memories Fernlet keeps so it can respond thoughtfully over time — a memory drawn from a journal entry never holds your words, only that entry's mood (for example "bright" or "hard") or, if the on-device AI helper is on, a short summary the on-device model writes in its own words; your companion's appearance, wardrobe, coins, and milestones; cycle tracking, if you use it; photos you add to your private album; and your settings. Sensitive categories — period/cycle data, journal text, Worry Box notes, and any intimate-activity notes — are held in an encrypted, sealed store on your device, walled off so that on-device AI and networking code cannot read the raw data.
    **Workout details:** for each lift you log, the sets and reps, the weight of each set when they were not all the same, any warm-up sets (marked as warm-ups), the weight Fernlet suggested and how long you rested; for cardio, the time, distance and climb of each part; when you paused; your optional answer about how a lift's last rep went (easy, clean, slow or missed, and how far a missed rep got), your optional Easy, Good or Tough answer about how your cardio felt, and your optional 1 to 10 rating of a whole workout; and, if you chose a weight outside the suggested range, the reason you picked, if you picked one — too heavy, too light, equipment, pain, preference, or other. A "pain" answer keeps that lift's weight where it was next time instead of raising it. Fernlet uses your rests, those answers and the reason only on your device, to set your next suggestion; none of them is in your data export or in a training summary you share (see Artificial intelligence). Your 1 to 10 rating is in both, and a workout's distance is in the training summary. Like the rest of a logged workout, these details sync if you use iCloud sync. Heart-rate readings are never stored; the little Fernlet works out from them stays on this device (see Apple Health, below).
    **Workout settings:** your training experience, how long you have trained each lift (which Fernlet works out on your device from your logged workouts), the weights you have at each place you train, whether you want warm-up sets, any injuries and the muscles and movements you avoid, and an optional maximum heart rate you enter for your heart-rate zones. That maximum heart rate, and a higher one Fernlet learns from your hard cardio (see Apple Health, below), are kept on this device only: they are never synced, and Delete Everything removes them. Turning off Share with Health erases the learned one too.
    **Sensitive memories** — the private observations Fernlet infers about your patterns so it can respond gently — **never leave this device in any form**: they are not synced to iCloud, are not part of any backup (neither the optional encrypted backup nor your phone's own device backup), and are protected by your device's file encryption. On a new or restored phone, Fernlet works them out again from the logs on that phone.
    The key that opens the sealed store is locked to *this device's* security hardware (the Secure Enclave). That means sealed data cannot be recovered on any other device — or on this one after it has been erased, reset, or replaced — from any device backup, even with your correct app passcode. The only way sealed data can follow you to a new phone is the opt-in encrypted backup below. If the sealed store can no longer be opened on this device, the app tells you so plainly instead of failing silently.
    Separately, for new installs Fernlet's local data files (the sealed store and your local history database) are excluded from your device backup by default; if you were already using Fernlet before this default existed, the app asks you once, plainly, which you prefer. You can change this any time with "Include local data in iOS backup" in Privacy & Data. That toggle does not cover photo files (see Photos). Some files are kept out of device backups whatever it says — among them your sensitive memories and the file of daily readings Fernlet takes from Apple Health (Apple Health, below, names the one Health-derived file that is not).
    **On Apple Watch.** If you use Fernlet on Apple Watch, your iPhone sends it today's workout, and the watch sends back what you did. They talk directly to each other, not through us. A workout you finish without your iPhone stays on the watch until your iPhone has saved it, and is then removed from the watch. During a run, walk or ride outdoors that you start on the watch, it uses your location to measure the distance, climb and route, and to guide you back to the start if you ask. The route goes to your iPhone, which keeps it only if "Save new routes" is on, and is deleted from the watch once your iPhone has it. When you open Fernlet on the watch, or during a workout outdoors, your iPhone sends the watch the part of your map near you, with your worn paths there, so the watch can draw it. If your iPhone has a trail map of that ground, it sends the part near you as well. The watch keeps it only while Fernlet is open or the workout runs. Outside a workout, the watch uses your location only to show where you are on the map, to ask your iPhone for the part near you, and to notice when you leave a place, and keeps none of it. Your routes and places stay on your iPhone. For the watch face, the Smart Stack and the Today page, your iPhone also sends the watch your companion's name, look and how it's doing, today's water, whether today is a rest day, your bedtime and wake-up time, and how Fernlet addresses you; the watch keeps only the latest. Water, a feeling or a breathing session you log on the watch goes to your iPhone and is removed from the watch once your iPhone has it. Grounding is never recorded, and your cycle, intimacy log, journal text, calories and body weight are never sent to the watch.

    ## Apple Health (HealthKit)
    With your permission, Fernlet reads from Apple Health, each kind only while you share it (in Settings → Health, or when Fernlet asks at the moment a feature needs it): workouts, including ones other apps saved to Apple Health, and the effort rating of a workout (yours, or Apple Watch's estimate), which Fernlet reads only to tell a light session from a hard one and does not keep, plus step count, active energy, and exercise minutes; sleep analysis (including sleep stages), resting heart rate, and heart-rate variability — plus respiratory rate and sleeping wrist temperature if you turn on "Notice body tension"; heart rate during guided workouts, only if you turn on "Heart rate during workouts" in Workout setup, and only while you do cardio or lift in a guided workout, including the rests between sets (below); mindful minutes; your age, sex, height, and weight, for your nutrition targets; and, if you use cycle tracking or intimate logging, your cycle observations and sexual-activity events.
    Fernlet writes to Apple Health only what you log yourself, only in the categories you have separately granted — Apple asks per category, and declining any one of them simply turns that write off — and only while Fernlet's own **Share with Health** switch is on and that kind of data is shared in Settings → Health; with either off, Fernlet writes nothing to Apple Health. It asks about workouts at most once, the first time you log or start one, and never again once you decline or turn Health off in Settings. If a later version adds a new kind of workout data, Apple Health asks you about that kind once. What it may write: the **workouts** you log, so they count toward your Apple activity rings, with their distance, climb, pauses and energy, and the 1 to 10 effort you gave, when there are any (never your route, and never a heart-rate value); your **cycle data** if you use cycle tracking (menstrual flow, basal body temperature, cervical mucus quality, ovulation test results, and spotting — the clinical samples, so your own Health app shows a complete Cycle Tracking picture, while the notes you write about your cycle stay sealed and encrypted on your device); **sexual activity** if you use intimate logging (the event and, if you record it, whether protection was used — your notes stay sealed); **mindful minutes** when you finish a breathing session; and **height and body mass** from the body profile you enter, when body measurements are shared with Health. Fernlet never writes your journal text, your mood, your hydration, or your hygiene log to Apple Health. When you remove a workout or delete a cycle day, Fernlet also removes the copy it wrote to Apple Health — even while sharing is off — and it can only ever remove samples it wrote itself.
    **Nothing Fernlet reads from Apple Health is stored in iCloud by Fernlet** — not in iCloud sync, not in the encrypted backup, and not in your device backup. Your Health readings, the workouts other apps saved to Apple Health, and the age, sex, height and weight Fernlet reads for your body profile stay on the device that read them, in a device-only file that is also excluded from your device backup; each of your devices reads Apple Health for itself. Turning off Share with Health, or deleting everything, erases that file. If you turn on "Notice body tension", the 60-day history of heart-rate variability, resting heart rate, breathing rate and wrist temperature it compares against is kept the same way — on this device only, never synced, and excluded from your device backup; turning the setting off, or deleting everything, erases it.
    **Heart rate during guided workouts (off by default).** If you turn on "Heart rate during workouts", and Fernlet's workout sharing with Apple Health is on, Fernlet runs an Apple Health workout session while you do cardio or lift in a guided workout. It reads your heart rate live from a heart-rate sensor paired with your iPhone. During cardio, Fernlet shows the latest reading against the part's target zone — on the workout screen, and on the Lock Screen and in the Dynamic Island while the run lasts — and, if you also turn on "Zone nudges", gives a light tap when it has stayed outside the zone for half a minute. While you lift, it shows no number. If your heart rate stays very high twice in one workout, Fernlet suggests a longer rest or a lighter weight.
    Fernlet holds the readings in memory only: they are never saved to your records, never synced, and never included in an export, and Fernlet writes no heart-rate value to Apple Health. It keeps only what they showed: for a day when hard cardio took you above your maximum, the date, the highest rate you held, for how long, and the maximum in use; a higher maximum, if three such days agree; and a mark on a lift where your heart rate stayed high, or on cardio that ran above its target. These are kept on this device only: never synced, never in your phone's device backup, and never in an export or a training summary. Turning off Share with Health, or Delete Everything, erases them, and deleting a workout erases its marks. Turning off only "Heart rate during workouts" stops new ones.
    When the cardio or lifting ends, the session's own workout record is discarded, so the workout appears in Apple Health once, as the one you log; Apple Health keeps the heart-rate readings your sensor recorded, as it does for any workout app. Both switches are kept on this device and never synced.
    Health data is used only on the device that read it — for your companion's state, your trends, your nutrition targets, and your workout suggestions — and is never sold, used for advertising, or shared with us or any third party. Your daily wellbeing score, your companion's state, the coins you earn for an active day, and today's training readiness are Fernlet's own results, worked out partly from these readings; with iCloud sync on they sync with the rest of your app data, while the readings themselves never do. Deleting Fernlet does not delete samples it wrote to Apple Health — remove those in the Health app if you wish.
    **Workout suggestions.** Fernlet's workout planner uses these readings too, on your device. Your sleep, resting heart rate and heart-rate variability over the last few days set today's training readiness — whether today suits light, moderate or hard training — which shapes the workout Fernlet suggests. When a lift stops progressing, your sleep over the last two weeks (from your own sleep log first, then Apple Health) is one of the things Fernlet checks before suggesting what to change. And your age and resting heart rate set the heart-rate zones guided cardio aims for, unless you enter your own maximum heart rate. If you use "Heart rate during workouts", hard cardio above your maximum on three different days can raise that estimate, and your zones with it; Fernlet tells you, and you can undo it. If you entered your own, Fernlet only suggests a higher one. A lift or cardio where your heart rate ran high doesn't get harder next time.
    **Your companion's feelings.** Your companion also shows how it feels right now — happy, sad, tired, sleepy, hungry, thirsty and a few more. Fernlet works each feeling out on your device, moment to moment, from things the app already holds: the mood tag on today's journal entry or check-in, how long it has been since you logged a meal or some water, the bedtime you set, a friend's heart, a recent pet, and — only if you turned on "Notice body tension" — that reading. A feeling is never saved to your records, never synced to iCloud, never shown to friends (they still see only thriving, okay or struggling), and never included in an export. The Home Screen widget can show seven of these feelings (happy, sad, tired, sleepy, asleep, hungry and thirsty); to do that, the app keeps a short list of today's feelings in the file it shares with the widget on your device, which Delete Everything removes. Lock Screen widgets show only your companion's daily state, never a feeling, except asleep, which shows nothing about your day. You can turn the hunger and thirst cues off, and set your companion's bedtime, in Settings → Appearance → Companion feelings; those settings are kept on this device and never synced, though your bedtime and wake-up time also go to your Apple Watch if you use Fernlet there.

    ## iCloud sync and encrypted backup (optional, you choose)
    During setup you choose whether to keep your data only on this device or sync it to iCloud. If you enable iCloud sync, your core app data — including core memories, your friends list (the display names and public keys of the friends you added in person, when you added and last saw them, and any block or report you made) and a log of your recent in-person sessions (which friend, when, and what kind of item was sent or received, never the item itself) — is synced to your own iCloud private database using Apple's CloudKit, associated with your Apple ID under Apple's standard privacy model — we cannot see it, and you can turn it off or delete the cloud copy any time. Nothing Fernlet reads from Apple Health is part of that sync, and neither are your sensitive memories. Journal *text* is not part of that sync: the days and structure of your journal sync, but the words you wrote are sealed on your device and leave it only as ciphertext, through the opt-in encrypted backup. Core memories never hold your journal text either: a memory drawn from a journal entry syncs as the entry's mood or, with the on-device AI helper on, as a short summary the on-device model wrote, which Fernlet checks is not a copy or an excerpt of your entry and uses no clinical language — though, being a summary, it does say what the entry was about. You may separately opt in to an encrypted backup of period data, journal entries, intimate logs, your passport (its stamps, trips and flights), and/or your own photos (see Photos below); before that data leaves your device it is encrypted (AES-256-GCM) so Apple stores only unreadable ciphertext. Because the key lives in your iCloud Keychain, if you permanently lose access to it on all your devices, that encrypted data cannot be recovered unless you made a recovery code — you are told this when you enable it. In Privacy & data you can make an optional 12-word recovery code: Fernlet shows the words once and keeps no copy; your iCloud private database holds only your backup keys sealed so that only those words can open them (HPKE with X25519 and ChaCha20-Poly1305). If iCloud Keychain is lost, typing the words reopens your encrypted backups. The code opens backups only, never your Fernlet passcode; making a new code stops the old one working; if you lose both the code and iCloud Keychain, no one can open the backups, including us; and Delete everything removes these sealed keys with the rest of your iCloud data. Because the sealed store's key is locked to this device (above), this opt-in backup is the *only* way the sealed categories can be recovered on another or an erased device — without it, sealed data is unrecoverable off this device, full stop. The journal, period-data and intimate-log parts of this backup work with or without a Fernlet passcode. Sensitive memories are never backed up, by design; if you had switched on the former encrypted backup of sensitive memories, Fernlet deletes that copy from your iCloud automatically. Notes you let go of in the Worry Box are deliberately excluded from every backup — they exist only on this device and do not survive a device erase. Period-data backup is a deliberate, clearly-warned opt-in.

    ## Photos
    Photos are stored encrypted in the app's private storage and are never sent to any server or to any AI service. The only analysis of a photo happens on your device, and only to log food. Apple's Vision framework reads a barcode or a nutrition label in a photo you take or choose for that. If the on-device AI helper is on and you ask Fernlet to identify a meal from a photo, Apple's on-device AI model (on iOS 27 and later) or its Vision framework suggests what food that one photo shows, using the name you typed for it if you gave one and, when you are at a place Fernlet already knows or a restaurant you just arrived at, that place's name and up to five meals you logged there. You review the suggestion before anything is logged. The photo, the name and the place never leave your device for this, not even to Apple's Private Cloud Compute. By default photos are also never uploaded to CloudKit: they leave your phone only inside your standard iCloud device backup, through the app container. There is exactly one exception, and it is off unless you turn it on. If you switch on "Sealed backup for your photos" in Privacy & Data, your own meal, recipe and gym-progress photos are backed up to your own iCloud private database — encrypted on your device first (AES-256-GCM), so Apple stores only unreadable ciphertext, and still never sent to us or to any AI. Photos friends have shared with you are never part of that backup. Once that backup has actually stored your photos, Fernlet locks their encryption key to this device so future device backups can no longer open them. The lock protects only backups made *after* you turn it on — a device backup made *before* still carries a working copy of the key. The lock is permanent, and from then on the encrypted backup is how those photos come back on a new phone. You may explicitly export an individual photo to your system Photos library with a "Save to Photos" action — a one-time export you initiate, not automatic sync. Fernlet does no face recognition, and apart from the food-logging reads above, no analysis of your photos.

    ## Friend features and households
    To support optional in-person friend features, Fernlet generates a cryptographic identity for your device. The keys stay in this device's Keychain and never sync to iCloud Keychain — a new phone starts with a fresh identity, and you re-add friends in person. Your public key is the only persistent identifier shared with friends; your private keys never leave your device. By default, friend features work only when two people are physically near each other, over a short-range encrypted connection — no friend server, and no remote friend activity. When a session is live, Fernlet may ask iOS for a short spell of background time so the connection survives you leaving the app; that continuation uses your local network and some battery, iOS may refuse or end it at any time, and nothing already saved is lost when it does. Meeting someone new by tapping phones: with Connect by tapping phones on (Privacy & data, on by default), Fernlet listens only while Home or Friends nearby is on screen and the app is open. Before anyone says yes, your phone sends only short-lived random codes that change every time you open one of those pages and at least every 15 minutes, so a phone nearby cannot follow yours or match it to a later connection. When another Fernlet on one of those pages is within about 3 m, both phones show "Someone with Fernlet is close" — so a nearby person whose phone is also on one of them can tell you use Fernlet. Only when you hold the phones together does each phone see the other's name and companion, and your public key is shared only after you both tap Start hangout. Turn the switch off and phones coming together do nothing. Sharing a recipe or a workout in person: before you share, nearby phones see your name only if they belong to friends you added, which recognize yours by rotating codes only the two of you can work out; anyone else sees no name. Turn on Show my name to everyone (Nearby friends, off by default) to let every nearby Fernlet see it. When you add a friend in person, your devices exchange display names, public keys, avatar appearances, and a *fuzzy* wellbeing vibe (e.g. "thriving," "okay," "struggling"). Friends never see your numeric score, goals, cycle information, or any raw health data. Fernlet keeps a few records of your time with friends: the hearts you've sent and received, each friend's vibe and look from when you last met, how often you see each of them, the group activities you've hosted or joined, the reports you and your friends have made, who was at your last hangout, and, for up to 7 days after a hangout, the people you haven't yet said whether to keep as friends. These stay on this iPhone, apart from the reports passed on to friends you meet (Section 9): they are never synced or put in a backup, and Delete Everything erases them. Your friends list, your connection log and the names of friends who designed clothes you own are different: they sync to your own iCloud if you turn on iCloud sync (Section 4). Photos friends shared with you stay on your photo wall, and in your device backup, until you delete them, even after Delete Everything. Hangout photos you haven't chosen yet also stay only on this iPhone. They are never synced or put in a backup, and they keep waiting for your choice, even after Delete Everything.

    There are two optional exceptions: hearts delivered later, which is off unless you turn it on, and a household, which exists only if you join one. With "Deliver hearts later," a heart you send to a friend you already added in person is sealed end to end and left in a shared iCloud drop-off area under a rotating, meaningless tag, so their phone can pick it up later. Only sealed hearts go there — never your own data, and nothing that names either of you; we cannot read them. Only the device that sent a heart can delete it, so use Delete Everything (or turn the setting off) before you uninstall and Fernlet clears the ones still waiting; otherwise they stay there as unreadable ciphertext that nothing can address afterwards.

    **Living together: households.** You can join a household with up to seven people you live with. Everyone joins in person, and nobody can add you from afar. Joining shares only your name and how your companion looks: you choose which recipes and products to put in.

    These sync between the household's devices through iCloud, sealed on your device first so that only the household can open them: recipes you put in and the versions you share, with your name on them; ingredients, scanned products and foods you made by hand, with your name on them, but not when you scanned them or how much you had; the grocery list and the household's basics, apart from items under Just you; the home gym's equipment; and the house with its plants and pets; and how your companion looks. We cannot read them, and Apple stores the household's copies only in sealed form. Apple can tell which accounts share a household, and when something changes, but not what it is.

    These pass only when you are together, device to device: dishes put on the table, leftovers you don't mark Mine, and joining a walk. A dish shows its recipe, who cooked it and when. A walk you let people join shows your name and that you are walking, to household members and hangout friends close by. While Catch up in person is on and Fernlet is open, someone close by with the right tools could tell that your device is in a household, and for up to 15 minutes which devices near it belong to the same one, but not whose they are, which household it is or what passes between them.

    The household never sees what you ate or how much, whether you logged a meal, your goals, scores, workouts, health data, journal, cycle or map, or whether you are home. If you turn it on, a pet can show that it had a walk today. That line syncs through iCloud with the pet, with no name, time or route; in a small home, others may still work out who went. If you plan or cook with a recipe someone else put in, its name is saved with your own data. If you log a product someone else put in, or use it in a recipe, its name and numbers are too.

    Your Just you list, your Mine leftovers and whether you've answered "Have some?" go only to your own devices, through your own iCloud, if iCloud sync is on. Who you've blocked in a household goes to your own devices the same way, sealed, even with iCloud sync off, or directly between them when they're near each other.

    When you leave, nobody is told. What you put in stays with the household, and you keep a copy of every recipe. Turn any part off for this device in the household's page.

    Things you put in a household are kept on its members' devices and, sealed, in their iCloud. After you leave, or use Delete Everything, they stay with the household with your name on them, and are the others' to keep or delete. Delete Everything tells you this before it starts.

    **Separately from the friend features: sharing a recipe or a workout in Messages.** Fernlet includes an iMessage app. It lists the recipes, upcoming planned workouts and workouts you finished in the last two weeks that the Fernlet app has prepared for it — a list kept on your phone that only Fernlet and its extensions can read, which never contains your journal, cycle or intimate data, health readings, photos, friends, or location. When you pick one and send the message, the card carries that item to everyone in the conversation through Apple's Messages service, under Apple's privacy terms and not through any server of ours: a recipe's name, servings, ingredients with their amounts and macros, steps, any notes you wrote on it, and — if you made it in parts, like a salad and its homemade dressing — the name of each part; for a workout, its name, exercises, sets and reps, its day and any notes you wrote on it if it's a planned one, and the weights you lifted only if you chose to include them. Your notes on a finished workout, its effort, calories, heart rate and the day you did it aren't included. Anyone in the conversation, and anyone they forward it to, can read what the card carries; we never see it, and Fernlet cannot take it back once sent — it stays in that conversation under Apple's retention, not ours. A card you receive is only a suggestion: nothing is saved until you open it in Fernlet, review it, and confirm. The copy Fernlet keeps while a card waits for your review is deleted after seven days, or by Delete Everything, which also empties the list the iMessage app shows.

    **Coaches.** If you pair with a coach in person, Fernlet keeps a pairing key for that coach, one per coach. Unlike the keys for friends, this key is stored in iCloud Keychain. A new iPhone signed in to your Apple Account still recognizes your coach if your coach list comes over too, in a device backup with "Include local data in iOS backup" on. Apple encrypts iCloud Keychain end to end; we cannot read it.

    Fernlet also keeps a short list of your coaches on your phone: each coach's name, an ID and the day you paired. This list is not synced to iCloud. It is part of your device backup only if "Include local data in iOS backup" is on.

    A plan a coach hands you becomes planned workouts in your calendar. Each one carries that coach's ID (a random identifier, not a name), and syncs with your workouts if iCloud sync is on. Their notes also say your coach's name. Both stay on those workouts after you remove the coach.

    A coach can hand you plans and recipes. They never see your journal, periods, intimacy, friends or places. Pairing sends your coach's device only the name you go by nearby in Fernlet ("iPhone" if you haven't set one) and a pairing key.

    **Location and the map.** Location is optional. If you allow it, Fernlet uses it on your phone to place your companion on the map and to uncover the map as you go, and, as before, for gentle weather-based prompts and, if you choose, to tag an in-person group activity. What Fernlet keeps is a coarse record of the parts of the map you have uncovered (cells about 35 m across) and, while "Save new routes" is on, the line of each walk you record yourself and of each guided run, walk or ride you take outdoors, plus where your workout spaces are if you ask it to remember them. The record also marks, more lightly, the ground you only drove or rode past, and Delete map history removes it with the rest of your map. While a walk you started or a guided workout outdoors is under way, Fernlet also keeps its line so far, so it isn't lost if Fernlet closes; that copy is deleted once the walk or workout is logged, or, if your iPhone was locked then, when you next open Fernlet. All of it is encrypted on this iPhone only, apart from the part of your map near you that goes to your Apple Watch if you use Fernlet there ("On Apple Watch", above): never synced, backed up, exported, shared with friends (apart from a road trip's road, below), given to the AI or sent to us, and you can delete it at any time in Settings → Home map. You can also delete one route from its workout in Move. A guided workout's distance and climb are part of the workout you log, so they stay with it, sync if you use iCloud sync, and go to Apple Health if you share workouts. Its line never syncs and never goes to Apple Health. The one exception is your passport: its stamps, trips and flights go in the passport's own sealed backup if you use it. Fernlet uses location in the background only during a walk you started or a guided run, walk or ride outdoors, or if you turn on the optional background mapping, which notes the places you stop at and, while you're driving or riding, the road you take; to notice a trip starting, it asks iOS to tell it when you leave a place, then checks for a couple of minutes. It checks the same way when you close Fernlet while you're on the move. If that check finds you walking, it keeps following your walk so the map uncovers along it, and stops a few minutes after you stop. If you turn on the tracker diary in Settings → Home map, Fernlet keeps for 48 hours a list of what background mapping did and when (that it woke, checked, or followed a walk or a drive, and how many location readings it got), with no places in it; it is encrypted on this iPhone with your map, never leaves it, and is deleted with your map history or when you turn the diary off. If you turn on background mapping, Fernlet also counts how often you pass along each part of the map, by road, rail or water, and when you last did, so the roads, railways and ferry crossings you use most can show on your map and fade when you stop using them; it is encrypted on this iPhone with the rest of your map and deleted with it. It also keeps each ride (the day, when it started and ended, and the way it went) until you forget it or clear your map, so you can change or forget one ride. A ride with no GPS, such as a subway, is worked out afterwards from the gap in GPS and your iPhone's motion data, and kept as a straight dotted line between where the GPS stopped and where it came back; it uncovers nothing, and you can forget it like any ride. If you turn on background mapping or Log my bike rides, Fernlet uses your iPhone's motion data to tell when you're walking, riding in a car, on a train, bus or boat, or cycling, on this iPhone only, so your trips map properly and, with Log my bike rides on, your bike rides are logged as exercise; it never keeps the motion data itself. To tell when you're driving, it also notes the Bluetooth audio devices your iPhone is connected to during a drive, on this iPhone only: it keeps a scrambled tag for each, and the name only of a car it learns or you confirm is yours. If you start or join a road trip with friends you're with, Fernlet shares with them, in person over the same direct connection as a hangout, the road you drove together and the photos you took on the trip, and their phones share theirs with you. Each person gets only the stretch they were there for. It's kept on each iPhone like the rest of your map and photos, and a friend's trip photos sit on your map where they were taken. Nothing goes through a server. The map itself is drawn by Apple Maps, which receives the area on your screen in order to send its map images, under Apple's privacy terms; it never receives your map history or the lines of your walks and workouts. When you open a workout's route, that area is the one the route covers. Location is never attached to your identity for us. On high ground, Fernlet compares your iPhone's altitude with the map's heights, so the Home map can zoom out farther. This is worked out on your iPhone. The altitude is not kept for it and is never sent. Where the map shows hiking trails, Fernlet works out which ones you have walked from the walk lines already saved on your iPhone. That count is worked out again each time and is not stored.
    With Where you've been in Private, Fernlet also keeps a rolling 30-day timeline of the places you stopped at, collected while Fernlet is open and, if you turn on background mapping, through the day. It also keeps a list of Places you return to, which holds only a visit count, never dates. A small summary on this iPhone, never synced or backed up, keeps each place's kind or your own name for it, the day you were last there and a recent visit count, so Home can gently suggest a place you haven't visited in a while. By itself, Fernlet keeps only everyday places: food and drink, gyms, parks, beaches and campgrounds. Any other place is kept only if you add it yourself, and places like doctors' offices, lawyers or therapists are never named for you. When you take a photo with the camera on your own at one of those everyday places, Fernlet keeps where it was taken, so the photo can sit on your map; anywhere else, it keeps no place. You can put a photo on the map yourself. All of this is encrypted on this iPhone only: never synced, backed up, exported, shared, given to the AI or sent to us. You can delete a day, a photo, or all of it, at any time. If you mark a place as your home (up to two) or as a hotel you stay at, Fernlet keeps it, encrypted on this iPhone only and never in a backup, to uncover the map around it and to welcome you back when you return; it stays until you remove it in Settings › Home map. When you log a meal at a place Fernlet already knows, such as your home, a place you asked it to remember, a place you eat or a workout space, it keeps the meal's name with that place so it can offer the meal there again. It keeps no time or day with it. When you log a workout at a gym you asked it to remember or at a workout space, it keeps which workout it was, so the map can pick that place's building. Like the rest of your places, this stays sealed on this iPhone and is never synced, backed up, exported, shared, given to the AI or sent to us. If you add the map widget, Fernlet gives it a picture of the map around you, with your marked places, saved trails, and the paths and roads you use most, on this iPhone only and never in a backup; the history of where you've been stays sealed in Private, apart from that small summary for Home, and the widget's copy is deleted whenever you delete your map history.
    To name a place you stop at, or to offer a meal or a workout where you've stopped, or to check where a photo you take on your own was taken, Fernlet asks Apple Maps what is near you, only while Fernlet is open. For a place you return to, Fernlet keeps Apple's reference to it and, for a place to eat or a gym, its own word for the kind of building to draw, such as café or gym, never Apple's name or details. It asks Apple Maps about the place again, by that reference, when you look at your places or your map. When a drive ends, Fernlet asks Apple Maps which places are nearby, so it can offer things like checking in at a hotel, logging a meal at a restaurant or starting a workout at a gym; only that location is sent, with nothing about you attached. When you tap a subway ride on your map, Fernlet asks Apple Maps for the stations near its two ends, in the same way. If you search for a place to add a trail map for, the words you type go to Apple Maps when you tap Search, along with the area the map on that screen is showing. Fernlet keeps only the name you give the place and where its pin is.
    **Airports and flights.** With Airports and flights on, Fernlet notes the airports you visit and the flights you take from your location, and keeps them in your passport, encrypted on this iPhone and carried only in the passport's own sealed backup if you use it. If you add past flights from a Flighty export file, Fernlet reads the file on this iPhone and keeps only each flight's date, airports, gate times, aircraft type and tail number; it doesn't keep the file and never contacts Flighty. The aircraft type and tail number stay in your passport, encrypted on this iPhone, so the map can point out a plane you've flown on and the passport can stamp each type you've flown. If you turn on Flights from Calendar (iOS asks for full access to your calendar), Fernlet reads your calendar's events on this iPhone to find flights, keeping only each flight's date, airports and times, plus a scrambled tag so it won't add an event twice, and dropping booking codes, links and notes as it reads; it never opens a link or changes your calendar. It looks from two days back to 60 days ahead each time you open Fernlet, and once further back when you turn it on. A flight it finds counts as yours only once Fernlet sees you take it or you add it yourself; then it draws your routes and fills the passport's Flights page, but never stamps an airport or uncovers the map. A flight that's only in your calendar, like a friend's you're picking up, stays planned and is let go a couple of days after it leaves. Sprout's memory can note which city you travelled to, so the AI on your iPhone can mention it; only the city and the day, never the airport, times or where you were.
    **Live planes nearby (off by default).** If you turn on Live planes nearby, then while the map is open Fernlet asks adsb.lol, a community flight tracker, for the planes in the area the map shows. adsb.lol receives that area, rounded to a fixed grid about 55 km across, and your internet address, under its own privacy policy; nothing else about you is sent. Fernlet asks at most once every 30 seconds and 400 times a day, only while the map is in front, keeps nothing about the planes, and never adds them to your passport.
    **Downloaded maps (off unless you choose them).** If you choose Download maps, in setup or in Settings, Fernlet downloads detailed map regions, with rivers, lakes, coasts, land heights, named peaks and park outlines, as you need them: around your home or a hotel you've marked, where your flights and trips are going, including flights found in your calendar, and around you and ahead of you on a drive. If you also use Fernlet on Apple Watch, your iPhone downloads trail maps for it in the same way: map squares with land heights, trails, park edges, water and peaks, for those places, a little around each, and any place you add in Settings. The places you add for trail maps are kept in a list on this iPhone only. It is never synced or backed up, and deleting your maps deletes it. The map files come from storage we rent from Cloudflare. Your iPhone works out which regions it needs, and the request carries no name, account, device identifier or location. Cloudflare sees your internet address, the time and a meaningless file name. The files are encrypted, and Cloudflare isn't told which region you downloaded.
    It could still be worked out. Every copy of Fernlet can read the maps, so someone who took the app apart and had Cloudflare's records could match a file to its region, an area about 550 km from north to south, or about 110 km for a trail map. Trail maps are kept apart from the other maps, so those records would also show that an internet address uses Fernlet with an Apple Watch.
    We keep detailed request logs switched off. Cloudflare's reports show us totals, such as downloads by country. If its protection blocks or flags a request, we can also see that request's internet address and file name for about a month. We use that only to stop abuse.
    You can turn this off at any time and delete the maps you downloaded. With it off, Fernlet uses its standard maps and asks Cloudflare for nothing.
    Maps you download stay on your iPhone until you delete them or use **Delete Everything**. Cloudflare handles the requests under its own privacy policy.

    ## Artificial intelligence
    Fernlet's AI features run on your device using Apple's on-device models. Your journal text, memories, health data, photos, period data, and friend data are not sent to any external AI service. With the AI helper on, Fernlet may summarize a journal entry in a few words for your Core memory — on your device only, and never as a copy of your entry; with it off, Core memory keeps only the entry's mood. Some optional convenience features may look up non-personal reference data from public sources (for example, the nutrition facts for a packaged product), sending only the minimal query needed — such as a product name or a barcode number — and never your identity or sensitive information. Fernlet does not generate mental-health diagnoses and filters clinical language out of anything it stores.
    **Reading a post you share from Instagram or TikTok.** When you share a post from Instagram or TikTok to Fernlet and the share doesn't already include the recipe, Fernlet asks that site for the post, once, to read its caption. If the recipe isn't there, it may also fetch the post's pictures, which are read on your phone and then discarded, or, for a TikTok video, the text of what is said in it. The site sees your internet address and which post was asked for, as it would if you opened the link in a browser, with no cookies, no login and nothing that identifies you. Fernlet never does this in the background.
    When a recipe you import is in another language, Apple's translation on your iPhone can translate it. The recipe's text stays on your iPhone. Apple may collect which languages were used and that Fernlet asked, but not the text.
    **Looking up a barcode (off by default).** When a barcode you scan isn't one Fernlet recognizes, Fernlet can look it up on Open Food Facts, a free, open food database run by a non-profit. The first time, Fernlet asks for your permission; once you allow it, it looks up each barcode it doesn't recognize as soon as you scan it. It is the same *Web nutrition lookup* permission that lets a typed product search go to DuckDuckGo (in Settings → AI & data sources; it works only while the on-device AI helper is on), so allowing one allows both, and turning it off stops both. Only the barcode's number is sent, with the app's name and version; like any website, Open Food Facts also sees your device's IP address, under its own privacy policy. You see what it finds before anything is saved, and a product you keep becomes one of your own foods — on your device, and in your iCloud sync if you use it — marked "Data from Open Food Facts (ODbL)", because Open Food Facts publishes its data under the Open Database License. Each lookup is noted only on your device, in the AI activity log.
    **Copying a training summary for an outside assistant (off by default).** There is one place where you can deliberately take your data to an AI service Fernlet has no relationship with. If you turn on *Manual plan exchange* in Settings, "Share with a trainer" on the Move tab gains a button that copies a training summary — your workouts, macro targets and recent meals, equipment, the muscles and movements you avoid, and the workouts you've already planned for the coming weeks — to your clipboard as plain text, so you can paste it into an assistant of your choosing and paste the workout plan it writes back into Fernlet.
    This is off unless you switch it on, and Fernlet still sends nothing anywhere: the copying and the pasting are both actions you take. The copy is marked device-local, so it is not shared to your other Apple devices through Universal Clipboard. But once you paste that text into another app, that app has it, under its own privacy policy and not ours — Fernlet cannot reach it or take it back. The summary never includes your journal, period or cycle data, intimate data, photos, friends, location, or your private keys. A plan you paste back is shown to you day by day, and checked against the muscles and movements you avoid, before anything is added to your week. A plan can also change or remove workouts you had already planned; you see every such change, before and after, before accepting it. Nothing you have already logged is ever altered.

    ## What we do not do
    - We do not sell, rent, or trade your personal data.
    - We do not use third-party advertising or cross-app tracking.
    - We do not embed analytics SDKs that profile you.
    - We do not perform face recognition.
    - We do not operate a server that collects your health or journal data.
    - We do not keep a record of who downloads which maps.
    - We do not require an account or a login.
    - We do not hold a master key or any recovery backdoor. We cannot bypass or remove your app lock for you, and we cannot recover your sealed data — nobody can, not us, not Apple, not any future owner of the app. The only recovery route is the encrypted backup you may opt into.

    ## User content and safety
    If you create custom companion clothing and share it with friends in person, that content is governed by our in-app rules against objectionable content. You can report and block content and the people who share it; reporting hides the content on your device and blocks that person, and Fernlet keeps an on-device record used to limit abusive sharing. Because sharing is peer-to-peer, moderation works device to device: when you report an item, a signed record of that report — the item, the reason, the maker's key and your key — is passed to friends you meet in person so their devices can hide repeatedly reported content. The maker you reported is one of those friends, so a report is not anonymous to them. It never reaches us or any server.
    If several friends report items you shared, your own shop pauses for 30 days, and the app shows how long is left. A record of the pause stays on this device — even after Delete Everything, and even if you reinstall Fernlet — until the pause ends; it keeps only coded references to the reports behind it, never the reporters' names or keys.

    ## Your controls
    In Settings you can choose local-only storage or iCloud sync; turn encrypted backup on or off per category, including "Sealed backup for your photos"; lock your photos' encryption key to this device *without* any backup, if you prefer the protection to the recovery (clearly warned; permanent); choose whether Fernlet's local data files are included in your device backup ("Include local data in iOS backup" — excluded by default for new installs); reset the app lock, which permanently destroys every key that can open the sealed categories on this device (a crypto-erase — the sealed data on this phone becomes unreadable for good; a cloud copy in the opt-in encrypted backup, if you enabled it, is separate and survives a lock reset — turn that backup off to delete it); export your data as a file you can save or share (reached from behind a fresh biometric check, and it is *your* data, so it **includes your journal entries**; it leaves out period and cycle data, intimate-activity data, sensitive (Tier-2) memories, Worry Box notes, photo image data, and your private cryptographic keys, and the file states its own contents in a preamble); delete your iCloud copy; delete your data; and manage or wipe the memories Fernlet keeps. Because we hold no copy of your data on our own servers, you exercise these rights directly in the app.
    You can also set an optional *duress PIN*: a second app passcode with one response you choose. **Decoy** opens a view with sensitive content hidden and destroys nothing. **Silent wipe** immediately destroys every key that can open sealed data on this device — an instant, irreversible crypto-erasure — then deletes the remaining local data, your iCloud copies, and the samples Fernlet wrote to Apple Health, on a best-effort basis; encrypted backup data or in-transit hearts left off the device are unopenable ciphertext, removed when the purge completes — and if the purge cannot run (no network at that moment, or the app already deleted), they stay where they are, sealed and unreadable, and nothing can address them afterwards. **Recovery lock** is not deletion: it destroys this device's unlock keys, so everything sealed stays on the phone as unreadable ciphertext — a lock-out, not an erase — recoverable only in person, through a mutual QR ceremony with a second device *you* previously enrolled as your own recovery device; there is no cloud or remote route, and the recovery device is always your own, never us. Entering a duress PIN looks exactly like a normal unlock — nothing on the screen, in the unlock's timing, or in the app's activity log gives away that one is configured.

    ## Children
    Fernlet is not directed to young children. Intimate-tracking features are available only to users who indicate they are 16 or older, and stay hidden and unavailable to everyone else. For those users they are on by default — nothing is recorded unless you log it — and right after the age check, onboarding offers to turn them off; Settings → Period & sensitive content can hide them at any time. Hiding never deletes anything you have logged.

    ## Changes — and the promises that cannot change
    If we make material changes we will update the date above and surface the change in the app. Some of this policy is **permanent**: the following commitments are perpetual and bind this version of Fernlet, every future version, and any future owner or maintainer of the app.
    - **Data you logged under this policy is never retroactively repurposed.** Anything Fernlet stored while this policy was in force stays governed by the promises that were in force when you logged it. No future update may reach back and use, upload, analyze, sell, or share that data under weaker terms.
    - **The no-collection guarantee does not expire.** Fernlet is built so that the developer receives none of your health, journal, photo, memory, cycle, friend, or location data, and that guarantee binds every future version and owner — no future version may begin collecting from data you already entered.
    - **Weakening ever requires your fresh, affirmative consent.** Any future change that would send existing data somewhere new, or handle it less protectively, takes effect only for users who explicitly and separately agree to it after being clearly told what changes. Continued use, silence, or installing an update is *never* consent to such a change — and declining must either leave the app usable with your data handled under the old terms, or let you export and delete your data first.
    For everything else — clarifications, new features, stronger protections — continued use after an update means you accept the revised policy.

    How these promises are backed technically (build-enforced boundaries, a published network-egress inventory, and a standing invitation to audit the app's traffic) is described in the project's verifiability statement, published alongside the source code as Docs/Verifiability.md.

    ## Contact
    For questions about this policy or your privacy, \(contactClause).

    ---
    Fernlet is a wellness and self-care companion, not a medical device. It does not provide medical advice, diagnosis, or treatment. If you are in crisis, contact your local emergency services or, in the US, call or text 988 (the Suicide & Crisis Lifeline).
    """
}

// MARK: - Minimal markdown block model + parser

/// One renderable block of the policy document: a title, section header, paragraph, bullet, or rule.
///
/// Produced by ``PolicyMarkdown/parse(_:)`` and rendered by ``PrivacyPolicyView``; each case carries
/// its own `view` so the screen body is just a ForEach over the parsed blocks.
private enum PolicyBlock {
    case title(String)
    case header(String)
    case paragraph(String)
    case bullet(String)
    case rule

    @ViewBuilder var view: some View {
        switch self {
        case .title(let s):
            Text(s)
                .font(.fernlet(.header))
                .foregroundStyle(Color.bark)
                .padding(.bottom, 2)
                // T2-19: the policy is ~120 lines of prose in one scroll. Without the trait the
                // Headings rotor is empty and the only way through it is swiping paragraph by
                // paragraph. Two edits here light up all 15 headings, because every heading in the
                // document is parsed into one of these two cases.
                .accessibilityAddTraits(.isHeader)
                .accessibilityHeading(.h1)
        case .header(let s):
            Text(s)
                .font(FernletFramedFont.cardTitle)
                .foregroundStyle(Color.bark)
                .accessibilityAddTraits(.isHeader)
                .accessibilityHeading(.h2)
        case .paragraph(let s):
            Text(PolicyMarkdown.inline(s))
                .font(.fernlet(.body))
                .foregroundStyle(Color.bark)
                .fixedSize(horizontal: false, vertical: true)
        case .bullet(let s):
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                // The bullet as a framed moss pixel square (`b3-privacy-policy`).
                Rectangle()
                    .fill(Color.moss)
                    .frame(width: 6, height: 6)
                    .padding(1.5)
                    .background(Color.bark)
                    .alignmentGuide(.firstTextBaseline) { $0[.bottom] }
                    .accessibilityHidden(true)
                Text(PolicyMarkdown.inline(s))
                    .font(.fernlet(.body))
                    .foregroundStyle(Color.bark)
                    .fixedSize(horizontal: false, vertical: true)
            }
        case .rule:
            FernletDottedRule().padding(.vertical, 4)
        }
    }
}

/// Minimal line-oriented markdown parser for the policy text — headers, bullets, rules, paragraphs,
/// and inline bold/italic.
///
/// Deliberately tiny: it supports exactly the constructs the policy uses, so the display copy can
/// stay a readable markdown string shared verbatim with `Docs/Privacy-Policy.md` instead of
/// hand-built views.
private enum PolicyMarkdown {
    /// Splits the markdown into `PolicyBlock`s, one per non-empty line.
    static func parse(_ text: String) -> [PolicyBlock] {
        text.split(separator: "\n", omittingEmptySubsequences: false).compactMap { raw -> PolicyBlock? in
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { return nil }
            if line == "---" { return .rule }
            if line.hasPrefix("## ") { return .header(String(line.dropFirst(3))) }
            if line.hasPrefix("# ") { return .title(String(line.dropFirst(2))) }
            if line.hasPrefix("- ") { return .bullet(String(line.dropFirst(2))) }
            return .paragraph(line)
        }
    }

    /// Renders inline `*italic*` / `**bold**` while keeping plain text intact.
    static func inline(_ s: String) -> AttributedString {
        (try? AttributedString(
            markdown: s,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        )) ?? AttributedString(s)
    }
}

#Preview {
    NavigationStack { PrivacyPolicyView() }
}
