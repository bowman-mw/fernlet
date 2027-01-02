# Fernlet Privacy Policy

<!-- Maintainer note (not published prose): this text was finalized 2026-07-19 and revised
     2026-08-09 (Section 13 rewritten: perpetual no-retroactive-use commitments), 2026-08-11
     (opt-in encrypted photo backup; §4 backup-category list), and 2026-08-12 (2026-08-10/11
     security-hardening round: hard SE-binding of the sealed store, default device-backup
     exclusion, duress PIN, journal text removed from the plaintext-sync list, no-backdoor
     statement; intimacy age gate corrected to 16+ to match the shipped gate), and again
     2026-08-12 (§7 manual plan exchange: the opt-in clipboard export of a training summary to an
     outside assistant), and 2026-08-19 (§9 moderation-report disclosure: a report is signed and
     relayed to friends met in person — the reported maker among them — not merely device-local;
     finding L21), and 2026-08-19 (§6/§12 away-hearts disclosure: the opt-in "deliver hearts when
     apart" setting leaves sealed hearts in our CloudKit public database, deletable only by the
     sending device and with no server-side expiry, so "no friend server" is now scoped to the
     default configuration and "they age out on their own" is removed as false; §7 the clipboard
     copy is device-local — findings I32, L18), and 2026-08-20 (§3 Apple Health writes and §10
     export contents corrected to match the code: the previous text said Fernlet wrote "only the
     workouts you log" and "never" wrote period data, and that the export excluded all sealed
     categories. Both were WRONG and had been for some time — the app also writes cycle samples,
     sexual activity, mindful minutes, and height/body mass, each behind its own Apple permission
     prompt, and the export deliberately includes journal text because it sits behind a fresh
     biometric check. No app behaviour changed; the policy was corrected to describe behaviour that
     already existed and was always separately consented, so this is a clarification rather than a
     §13 weakening. Anyone who read the old text deserves to be told.), and 2026-09-24 (the
     2026-09-23 owner-decisions round, several parts of which correct text that had been false:
     §2/§4/§7 Core memory never holds journal text — an entry leaves only its mood, or, with the
     on-device AI helper on, a short on-device summary checked not to copy it; until this round a
     memory kept the entry's first 120 characters, which synced while §4 said journal text never
     did (earlier excerpts were not migrated: nothing tells them apart from words a user typed, and
     there is no real user data yet). §2/§4 sensitive (Tier-2) memories never leave the device in
     any form — they had synced in plaintext while §2 placed them in the sealed store; they now
     live in a backup-excluded device-only file, and the encrypted "sensitive notes" backup is
     retired, any old copy deleted from iCloud automatically. §3 nothing Fernlet reads from Apple
     Health is stored in iCloud by Fernlet — the readings had synced in the day records while §3
     said Health data was used only on the device; the read list is completed (it said "heart
     rate" where Fernlet reads resting heart rate and heart-rate variability, and omitted exercise
     minutes, mindful minutes, respiratory rate, wrist temperature and the body profile); writes
     now happen only while Fernlet's own switches are on — a logged workout used to be written with
     them off — with one ask at the first workout; the optional body-tension history, like the rest,
     stays on the device and out of its device backup. §4 the synced friends list and
     session log are named; they always synced. §5 "never analyzed" was wrong: Apple's on-device
     Vision framework reads the barcode, label or food in a photo taken to log food. §1/§6/§12 the
     iMessage app. §7 the Open Food Facts barcode lookup. §9 the shop pause, its remaining time,
     and its wipe-surviving record. §11 intimacy tracking has been on by default for users 16+ since
     2026-07-16 — "hidden and off by default" was wrong — and onboarding now offers to turn it off.
     The behaviour changes tighten protection and the new features send only what the user
     chooses, on a tap, so none of this weakens an existing promise under §13; anyone who read the
     old text deserves to be told), and again 2026-09-24, a second revision the same day (the
     2026-09-24 round: §3 your companion's feelings — worked out on the device, moment to moment,
     from what the app already holds, and never saved, synced, shown to friends or exported; six of
     them can appear on the Home Screen widget through a short list in the file the app shares with
     it, which Delete Everything removes; Lock Screen widgets never show one; the hunger-and-thirst
     switch and the bedtime are device-only settings. §6 a recipe made in parts carries the name of
     each part in a Messages card. Both are new disclosures — of processing that stays on the
     device, and of recipe content the user chooses to send — so nothing new leaves the device and
     no existing promise is weakened under §13), and 2026-09-30 (period-data design §10.5: §4 the
     journal, period-data and intimate-log backups work with or without a Fernlet passcode; the old
     sentence said they required the app lock, which stopped being true when the Private tab gained
     its no-passcode mode. A clarification that widens an option; nothing new leaves the device and
     no promise is weakened under §13), and 2026-10-20 (workout round 2, published as a draft; the
     owner approved every passage as written on 2026-12-01: §3 names workout suggestions as a use of Health data — sleep, resting heart rate and
     heart-rate variability set today's training readiness, recent sleep feeds the check on a lift
     that has stopped progressing, and age and resting heart rate set guided cardio's heart-rate
     zones — adds heart rate to the read list, and describes the opt-in live heart rate during
     guided cardio, which Fernlet holds in memory only; §2 lists the workout details and workout
     settings Fernlet stores: per-set weights, warm-up sets, the suggested weight, the
     Easy/Good/Tough rating, the reason for choosing a weight outside the suggested range (pain
     among them), training experience, a per-lift estimate of training age, weights on hand, warm-up
     preference, injuries and the avoid lists, and an optional maximum heart rate, which is kept on
     the device only (UserDefaults `fernlet.workoutCues.maxHeartRate`: never synced, cleared by
     Delete Everything). New disclosures of processing on the device and of fields kept with
     workouts and settings; nothing new leaves the device and no promise is weakened under §13), and
     2026-10-21 (companion widgets, published as a draft; the owner approved the passage as written on
     2026-12-01: §3 the companion falls asleep after
     the bedtime wind-down, so the Home Screen widget can show seven feelings, asleep among them, and
     asleep is the one feeling the Lock Screen may show, because it says nothing about the day. The
     widget's file also carries the companion's name and how it is dressed, both already kept by the
     app. A disclosure of processing on the device; nothing new leaves the device and no promise is
     weakened under §13), and 2026-10-24 (the World build's step 5c, approved by the owner on 2026-10-24:
     §6's location paragraph becomes "Location and the map" — the map, the fog's coarse cells, walk
     lines while "Save new routes" is on, workout-space pins, background location only during a walk
     or with background mapping on, Apple Maps receiving the area on screen — and the approved added
     sentence on Where you've been, Places you return to and solo photos' places. Everything stays on
     the device; nothing new is sent to the developer and no promise is weakened under §13), and
     2026-10-25 (the World build's round 6, both additions approved by the owner word for word: a place
     Fernlet won't name can be added by the person ("unless you add one yourself"), a solo photo with no
     place can be put on the map by the person, and a home (up to two) or a hotel the person marks is
     kept, encrypted on this iPhone only, to uncover the map around it and to welcome them back, until they remove
     it in Settings › Home map. Everything stays on the device; nothing new is sent to the developer and
     no promise is weakened under §13), and 2026-10-29 (the World build's round 7, approved by the owner
     word for word on 2026-10-26 with "Remember this place" anywhere: "By itself, Fernlet keeps only
     everyday places …" replaces "Both cover everyday places only …", because the person may now add any
     spot they stay at (a flat, a friend's), and places like doctors' offices are never named for them.
     Everything stays on the device; nothing new is sent to the developer and no promise is weakened
     under §13), and 2026-10-31 (the World build's airports and flights, approved by the owner on
     2026-10-31: §6 gains an "Airports and flights" paragraph — the airports and flights the passport
     keeps from your location, the Flighty export file read on this iPhone, and Flights from Calendar,
     which reads the calendar on this iPhone and keeps only each flight's date, airports and times;
     §4's sealed-backup list adds the passport (its stamps, trips and flights), and §6's "never …
     backed up" for map data now names the passport's own sealed backup as the one exception. The
     passport backup is off by default. Nothing new is sent to the developer and no promise is weakened
     under §13), and 2026-11-09 (trips that keep tracking; the owner approved the new Motion permission
     text on 2026-11-09, and this wording, published as a draft with it, was approved by the owner as written
     on 2026-12-01: §6's background mapping
     adds that Fernlet asks iOS to tell it when you leave a place and then checks for a couple of
     minutes, and motion data is read with background mapping as well as with Log my bike rides.
     With car signals (also 2026-11-09, published as a draft and approved the same way on 2026-12-01), §6 adds that Fernlet notes the
     Bluetooth audio devices connected during a drive, keeping a scrambled tag for each and the
     names only of the person's cars. And 2026-11-10 (road trip mode, every piece approved by the owner
     on its review page that day, this sentence word for word): §6 adds that a road trip you start or
     join shares its road and its photos with the people on it, in person only, each getting only the
     stretch they were there for, and the map's "never shared with friends" names that one exception.
     It is new data shared only after each person's own Join, which is the fresh, affirmative consent
     §13 asks for; nothing goes to the developer or a server.
     And 2026-11-15 (travel-day memories, the owner's gist, published as a draft; approved by the owner on
     2026-12-01 with the day named, see the 2026-12-01 note below): §6's "Airports and
     flights" adds that Sprout's memory can note which city you travelled to, so the AI on your iPhone
     can mention it — the city only, never the airport, times or where you were, and only while the AI
     runs on the iPhone. It stays on the device like every sensitive memory (§2).
     Everything stays on the device; nothing new is sent to the developer and no promise is weakened
     under §13), and 2026-11-15 (hotel check-in, asked for by the owner on 2026-11-15: "Ask apple maps
     whats nearby every time a drive ends. Add a privacy policy change"): §6 adds that when a drive
     ends, Fernlet asks Apple Maps which places are nearby, so it can offer things like checking in at
     a hotel, sending only that location. Apple Maps is already the map's destination and the point is
     where the person stopped; the answer is held in memory only, and a hotel is kept only if the person
     checks in. The effective date moves from November 10 to November 15, 2026. Nothing new is sent to the
     developer and no promise is weakened under §13.
     And 2026-11-16 (worn paths and frequent roads, the owner's calls of 2026-11-15, this sentence approved
     word for word): §6 adds that with background mapping on, Fernlet counts how often you pass along
     each part of the map and when you last did, so the roads you use most show and fade, encrypted on
     this iPhone with the rest of the map and deleted with it; the map widget's sentence adds the paths
     and roads you use most. Nothing new is sent to the developer and no promise is weakened under §13.
     And 2026-11-16 (ferry and train paths, direction approved as P1 on 2026-11-15; published as a draft
     with PR #194, and the wording approved by the owner as written on 2026-11-19, "wording is good",
     release review finding F7): §6's motion sentence adds riding on a train, bus or boat; the
     frequent-roads sentence counts passes by road, rail or water and names railways and ferry crossings;
     a new sentence says Fernlet keeps each ride (the day, its start and end, the way it went) until the
     person forgets it or clears the map, so one ride can be changed or forgotten. All of it stays on
     the iPhone, encrypted with the map; nothing new is sent to the developer and no promise is weakened
     under §13.
     And 2026-11-19 (live planes, both passages approved by the owner word for word on the live-planes review page
     that day): §6 gains "Live planes nearby (off by default)" — while the map is open, the area the map shows,
     rounded to a fixed grid about 55 km across, and the internet address go to adsb.lol, a community flight
     tracker, under its own policy, at most every 30 seconds and 400 times a day, with nothing about the planes kept
     and nothing added to the passport; and "Airports and flights" says a Flighty file's aircraft type and tail
     number are now kept, encrypted in the passport on this iPhone (they reverse Airports-Spec answers 24A/27A
     for those two fields only). A new third party receives the coarse area behind an off-by-default switch, so
     the effective date moves to November 19, 2026. Nothing goes to the developer and no promise is weakened
     under §13: the switch is the fresh, affirmative consent, and the App Store label adds Coarse Location (App
     Functionality, not linked, not tracking).
     And 2026-11-19 (the release review's policy pass, findings F7, F8 and F10; no app behaviour changed, both
     sentences describe what the code already does):
     (1) driven-past ground, the sentence the owner asked for on 2026-11-13, approved by the owner word for
     word on 2026-11-19 ("Wording 1 as applied", PR #212): §6's map record "also marks, more
     lightly, the ground you only drove or rode past, and Delete map history removes it with the rest of your
     map" (`DrivenFogStore`, `fog-driven.bin` in the map's own encrypted folder, cell ids only, since PR #142);
     (2) calendar flights, approved by the owner as written on 2026-11-19 ("Calendar flights wording is good"): the wording PR #202 proposed with its last clause made exact: a flight found in the
     calendar "counts as yours only once Fernlet sees you take it or you add it yourself", and one that is only
     in the calendar "stays planned and is let go a couple of days after it leaves". The old clause, "the
     flights it finds draw your routes and fill the passport's Flights page", stopped being true with PR #202.
     Both are clarifications of processing that stays on the iPhone; nothing new is sent anywhere and no promise
     is weakened under §13. The effective date stays November 19, 2026, the day these sentences were published.
     And 2026-11-20 (following a walk in the background; the owner picked option A of the city-walk
     investigation on 2026-11-21; both sentences were published as drafts and approved by the owner as written
     on 2026-12-01): §6 adds
     "If that check finds you walking, it keeps following your walk so the map uncovers along it, and stops a
     few minutes after you stop", and the motion sentence adds "walking" (Motion's walking or running is
     what tells a walk from standing about; `WorldWalkFollow`). Background location is used for longer than
     before behind the same off-by-default switch, so the effective date moves to November 20, 2026. Nothing
     new is kept (the map record is the same cells), nothing leaves the iPhone, and no promise is weakened
     under §13.
     Also 2026-11-20 (subway hops; the owner picked "build subway hops now" on 2026-11-21; both sentences were
     published as drafts and approved by the owner as written on 2026-12-01): §6 adds "A ride with no GPS, such as a subway, is worked
     out afterwards from the gap in GPS and your iPhone's motion data, and kept as a straight dotted line …"
     (`WorldSubwayHopWatch`; a trip of two points in the kept rides, no fog lifted, nothing counted), and "When
     you tap a subway ride on your map, Fernlet asks Apple Maps for the stations near its two ends, in the same
     way" (`SubwayHopStations`, through `AppleNearbyFinder`: two points, a 400 m radius and the public transport
     kind, on the person's tap only; the names are shown and never kept). A new use of an existing destination
     (Apple Maps) behind a tap; nothing goes to the developer and no promise is weakened under §13.
     Also 2026-11-20 (the tracker diary, the owner's pick of 2026-11-21, "events only, no places"; the sentence was
     published as a draft and approved by the owner as written on 2026-12-01): §6 adds "If you turn on the tracker diary in Settings → Home
     map, Fernlet keeps for 48 hours a list of what background mapping did and when …, with no places in it"
     (`WorldTrackerDiary`: `tracker-diary.bin` in the map's own encrypted folder under the buffer key, event
     tokens, times and counts only, no field for a coordinate; off by default, nothing in a decoy, removed by
     the vault's wipe on every wipe path and when the switch goes off). On-device only; nothing is sent
     anywhere and no promise is weakened under §13.
     And 2026-11-21 (the check on leaving Fernlet while moving; the owner's phone log of the evening of
     2026-11-20 showed the leaving fence waking Fernlet only eight times all evening, so a walk was followed only
     where the app happened to be opened; the sentence was published as a draft and approved by the owner as
     written on 2026-12-01): §6
     adds "It checks the same way when you close Fernlet while you're on the move" (`WorldMoveWatch`,
     `WorldLocationSource.listensOnLeaving`: only with Always and background mapping on, only when the recent
     readings or Motion show movement, the same two-minute check as after leaving a place). Background location
     is used at one more moment behind the same off-by-default switch, so the effective date moves to
     November 21, 2026. Nothing new is kept, nothing leaves the iPhone, and no promise is weakened under §13.
     And 2026-11-27 (arrival offers at a restaurant or a gym; the owner's picks N1-B to N7-A of 2026-11-27, N6-A
     giving both sentences word for word): §6's drive-end sentence becomes "When a drive ends, Fernlet asks Apple
     Maps which places are nearby, so it can offer things like checking in at a hotel, logging a meal at a
     restaurant or starting a workout at a gym; only that location is sent, with nothing about you attached", and
     the foreground sentence adds "or to offer a meal or a workout where you've stopped" after "To name a place
     you stop at". The drive-end lookup is the same single Apple Maps request, now asking for restaurants (with
     "Remember places I eat out" on) and gyms (with "Remember places I stop at" on) as well as hotels; the
     foreground one is the stop lookup that already runs while the map is open. The place's name and point are
     held in memory only and never shown on the button or written, and nothing runs in the background that did
     not before. A new use of an existing destination behind the existing switches, like the subway hops of
     2026-11-20, so the effective date stays November 21, 2026; nothing goes to the developer and no promise is
     weakened under §13.
     And 2026-11-29 (the quiet-place card, #225; the owner approved both sentences word for word on 2026-11-29):
     §6's Places you return to adds "A small summary on this iPhone, never synced or backed up, keeps each place's
     kind or your own name for it, the day you were last there and a recent visit count, so Home can gently suggest
     a place you haven't visited in a while", and the widget sentence becomes "the history of where you've been
     stays sealed in Private, apart from that small summary for Home". The summary is written when Private folds
     visits, under the device's buffer key, never in a decoy, and is deleted with the map history; it holds no
     Apple name, point or reference. Something new is kept outside Private, so the effective date moves to
     November 29, 2026; nothing leaves the iPhone and no promise is weakened under §13.
     And 2026-11-30 (a walk saved as it goes; the owner's pick "save and log" of 2026-11-30, and the owner asked for
     this clause the same day, then approved the sentence word for word on 2026-11-30): §6's Location and
     the map adds "While a walk you started is under way, Fernlet also keeps its line so far, so the walk isn't lost
     if Fernlet closes; it's deleted once the walk is logged." The walk in progress is sealed about once a minute
     in the map's vault (`walk-checkpoint.bin`, under the buffer key), whatever "Save new routes" says, never in a
     decoy, and removed once the walk is logged or dropped; after that the line is kept only under "Save new
     routes", as before. Something new is kept, if briefly, so the effective date moves to November 30, 2026;
     nothing leaves the iPhone and no promise is weakened under §13.
     And 2026-11-30 (the social-ledger line, decided 2026-11-13; the owner approved the wording word for word on
     2026-11-30, with the effective date kept): §6 names the records Fernlet keeps about time with friends and where
     each one lives. Device-only, out of every backup and erased by Delete Everything: the heart ledger
     (`ProximityHeartLedger`), friends' last-shared vibe and look (`FriendStateCache`), how often you meet
     (`ClosenessLedger`), group activities (`ProximityActivityManager`), reports (`ModerationLedger`, its own rows
     relayed as §9 says), hangout photos awaiting review (`PendingSessionPhotoStore`) and who was at the last
     hangout (`MeshSessionContext`). In the synced snapshot when iCloud sync is on: the friends list with its
     history (`ProximityTrustVault`, `TrainerAuditEvent`), the connection log (`ConnectionSessionLog`) and the
     designer names on clothes from friends (`FernletSettings.knownDesignerNames`). And one correction of an
     omission: friends' shared photos (the photo wall) ride the device backup and are kept by Delete Everything by
     design (`Docs/PrivacyWipeCoverage.md`, deliberate exceptions), which no copy said before. No app behaviour
     changed; this describes what the code already does, so the effective date stays November 30, 2026, and no
     promise is weakened under §13.
     And 2026-11-30 (reading a shared Instagram or TikTok post; the owner approved the paragraph as drafted on
     2026-11-30): §7 gains "Reading a post you share from Instagram or TikTok". When the person shares a post
     from one of those two sites and the share carried no recipe, Fernlet asks the site for that post once
     (its caption; then, only if needed, its pictures, read on the phone and discarded, or a TikTok video's
     spoken words as text), with no cookies, no login, no share parameters and never in the background; the
     full account is Docs/No-Tracking-Wall.md §4b. Two sites newly receive the internet address and which
     post was asked for, on the person's own share, so the effective date moves: to December 1, 2026, the day
     the change was published, on the owner's word that day. Nothing goes to the developer and no promise is
     weakened under §13.
     And 2026-12-01 (the owner's review sitting, "Decision Desk II"; no app behaviour changed): the owner
     approved, as written, every passage that was still a draft or had no approval on record. §2: workout
     details and workout settings. §3: heart rate in the list of what Fernlet reads from Apple Health, "Heart
     rate during cardio", "Workout suggestions", and what the companion widgets show. §4: the recovery code.
     §6: meeting someone new by tapping phones; who sees your name when you share a recipe in person (SEC-L29);
     the trip-start clause ("to notice a trip starting, it asks iOS to tell it when you leave a place, then
     checks for a couple of minutes"); "It checks the same way when you close Fernlet while you're on the
     move."; the walk sentence ("If that check finds you walking, …"); the tracker diary sentence; both subway
     sentences (the straight dotted line, and the stations asked of Apple Maps on a tap); the motion sentence,
     with "walking,"; and car signals. One sentence changed, on the owner's pick the same day: travel-day
     memories now end "only the city and the day, never the airport, times or where you were" (it read "only
     the city"), because Sprout's memory line names the weekday ("Flew to Denver on Saturday."). That describes
     what the code already keeps, on the iPhone only (`TierTwoMemoryEngine`), so the effective date stays
     December 1, 2026; nothing new leaves the device and no promise is weakened under §13.
     Before submission: (1) host this text at a public URL and enter that URL in App Store Connect, and
     (2) keep it in sync with the in-app copy in App/Fernlet/PrivacyPolicyView.swift (Settings →
     Privacy Policy) AND the hosted copy in Site/privacy/index.html. Any material change: update
     the effective date in all three.
     2026-12-01 (the owner approved the new read, "option 3", and then the wording as written,
     both on 2026-12-01): §3's read list adds the effort rating of a workout
     (`workoutEffortScore`, `estimatedWorkoutEffortScore`). It is read on the device to give a
     workout another app saved a level of light, moderate or hard; the rating is not stored, and
     the level stays in the device-only file with the imported workout. Nothing new leaves the
     device and no promise is weakened under §13.
     2026-12-02 (Log meal's usual meals lean toward where you are; the owner chose option A on
     2026-12-02: "go with a. known places are on the map and anyone can see it when opening
     fernlet"; option A was "known places and after a workout", and the wording is as proposed to
     them on the review page): §6's Where you've been paragraph adds, after the homes sentence, "When
     you log a meal at a place Fernlet already knows, such as your home, a place you asked it to
     remember, a place you eat or a workout space, it keeps the meal's name with that place so it can
     offer the meal there again. It keeps no time or day with it. Like the rest of your places, this
     stays sealed on this iPhone and is never synced, backed up, exported, shared, given to the AI or
     sent to us." A meal logged for today at a home, the hotel of a stay, a remembered place or a
     workout space keeps its id and name with that place in the places file's device side
     (`PlaceMealBook` in `places-device.bin`, under the buffer key; at most 30 meals a place and 100
     places); a place to eat keeps its meals as it already did (`EatingPlace`). Where the person is
     comes only from a reading the map already took, precise and no older than 15 minutes: logging a
     meal never starts location or asks for it. Each kind of place follows its own Home map switch,
     nothing is kept or read in a decoy, a deleted meal's name goes, a removed place takes its meals
     with it, and "Delete all of it", the app-lock reset, Delete map history and every wipe remove
     them. The lean for two hours after a workout keeps nothing new: it reads the food and workout
     logs. Something new is kept, so the effective date moves to December 2, 2026; nothing leaves
     the iPhone and no promise is weakened under §13.
     2026-12-02 (place buildings, shipped in #267 and #276 on 2026-12-01 without a policy change; the owner
     approved both sentences word for word on 2026-12-02): §6's Apple Maps sentence said "keeps only Apple's
     reference to it, never its details, and asks Apple Maps for its name again when you look at your places".
     Since #267 Fernlet also keeps its own building key for a favourite place to eat or a remembered restaurant
     or gym (`EatingPlace.building`, `WorldKeptPlace.building`), taken from Apple's category, which is read and
     dropped; Apple's name and category are never stored. The sentence now says so, and that the place is asked
     about again by its reference when the person looks at their places or their map (the map has asked for
     favourite places to eat's names since World build round 6). And after "It keeps no time or day with it." one
     sentence adds that a workout logged at a remembered gym or a workout space is kept with that place
     (`TrainingPlaceVotes` in `places-device.bin`: the workout's id and the building it points to, at most 30 a
     place), so the map can pick its building; it says nothing of time, because the workout it names has one in
     the log. A description of what the code already keeps, sealed on this iPhone; nothing new leaves the iPhone,
     no promise is weakened under §13, and the effective date stays December 2, 2026.
     2026-12-02 (recipe translation; the owner approved the paragraph as drafted on 2026-12-02, pick 9 of page
     CwAHZkSmw9LEzdagTYGxhg): §7 gains three sentences after "Reading a post you share": a recipe in another
     language can be translated by Apple's Translation framework on the iPhone, its text stays there, and Apple may
     collect that the app used the framework and between which languages (Apple's own documentation of
     `TranslationSession`). It runs only while Fernlet's AI is on and only for languages already on the iPhone.
     Nothing is sent to us or to a new address; no promise is weakened under §13, and the effective date stays
     December 2, 2026.
     2026-12-11 (rowing distance; the owner approved the sentence word for word on 2026-12-11): §3 says that
     Apple Health asks once about a kind of workout data a later version adds. "At most once" was not exact for
     someone who already shares workouts: Apple Health's sheet appears again for a type they were never asked
     about (the effort ratings since 2026-12-01, rowing distance now). A row's meters are written to and read
     from Health's own rowing distance type instead of walking and running distance, part of the workouts §3
     already names. A clarification: nothing new leaves the device, no promise is weakened under §13, and the
     effective date stays December 2, 2026.
     2026-12-11 (tapping on Friends nearby; approved by the owner as written the same day): the tap
     rendezvous listens on the Album panel's Friends nearby page as it does on Home, with the same random codes, the
     same rotation and the same switch, so §6's four mentions of Home name both pages. Listening happens on one more
     page, so the effective date moves to December 11, 2026; nothing new is sent, kept or shared.
     2026-12-12 (sharing a finished workout; the owner approved all the wording on 2026-12-12, "Yes to all"): §6's
     Messages list also holds workouts finished in the last two weeks; a workout card carries sets and reps, a
     planned one's day and notes, and the weights lifted only when the person includes them; a finished one's
     notes, effort, calories, heart rate and date never go. In person, a finished workout can be handed over as a
     recipe can, to the same people under the same switch. Nothing goes to us and nothing is sent without the
     person's own send. §1's line and §6's heading say "a recipe or a workout in Messages", since a finished one can
     go too. Something new can be shared, so the effective date moves to December 12, 2026, the owner's call.
     2026-12-12 (meal photos read by the on-device model; approved by the owner word for word the same day): §5
     says that on iOS 27 and later Apple's on-device model, not only Vision, may read the ONE meal photo a person
     asks Fernlet to identify, with the name they typed for it. Both stay on the phone: the app routes the picture
     under a tier that has no other rung than the on-device model (`AICapabilityTier.picture`), so Private Cloud
     Compute and other providers can't be reached with it whatever is added later. What a photo is used for is
     unchanged (logging food), nothing new is kept, sent or shared, and no promise is weakened under §13: photos
     are still never sent to an AI service. The effective date moves to December 12, 2026.
     And 2026-12-12 (day summaries are no longer written by AI; the owner approved the cut the same day): §7's
     examples of AI features drop "summarizing your day". The Journal day review is plain text the app's own code
     works out when it is shown, so nothing about it is kept, and the AI summaries older builds kept on the iPhone
     are deleted. The in-app page never listed the example, so its text is unchanged. Less is done with AI and
     nothing new is kept, sent or shared, so the effective date stays December 12, 2026.
     And 2026-12-13 (hangout photos and the keep-as-friends question; the owner approved both sentences on 2026-12-13):
     §6 no longer says Delete Everything erases the hangout photos waiting for a choice: like the photo wall they now
     stay (owner's decision of 2026-12-01), on this iPhone only and out of every backup. The list of records it does
     erase gains the people a hangout's "keep as friends" question is still open about (`SessionFriendOffer`), kept
     for up to 7 days so a force-quit does not lose the question. Nothing new is sent or shared, and no promise is
     weakened under §13; the effective date stays December 12, 2026.
     And 2026-12-14 (the place as a hint for a meal photo; the owner approved the sentence word for word that day):
     §5 says that when the person is at a place Fernlet already knows, or a restaurant they just arrived at, that
     place's name and up to five meals they logged there go with the photo to the on-device model, and stay on the
     device. Each kind of place follows its own existing switch; the hint is never saved or shown, and the AI log
     names only the fields. Nothing new is kept, sent or shared, and no promise is weakened under §13; the
     effective date stays December 12, 2026.
     And 2026-12-17 (households switched on; every sentence approved by the owner in the household spec, §14,
     §19's line about somebody nearby, and the products round's two edits): §1 item 2 names a household's
     sharing; §6 is retitled, its exception now names two, and a new passage, "Living together: households",
     says what syncs sealed through iCloud, what passes only in person, what the household never sees, and
     what goes only to one's own devices (blocks also directly between them when near each other, and the
     recipe-name sentence at the end of "The household never sees…": both placements approved 2026-12-17); §12 says what stays with the household after leaving or Delete
     Everything. Something new can be shared, so the effective date moves to December 17, 2026.
     And 2026-12-18 (companion looks in a household; the owner approved the words that day): §6's list of what
     syncs between a household's devices ends with "and how your companion looks", and "Joining shares nothing by
     itself" became "Joining shares only your name and how your companion looks". Since #394 each member's
     companion look is a sealed household row (`member-look`), so the house can draw the real companions. Something
     new is shared, so the effective date moves to December 18, 2026.
     And 2026-12-20 (the Apple Watch work's iPhone half; the owner approved every passage, A to L on the plan
     page, that day): §2 adds the rests, pauses, cardio parts and the two new answers a guided workout saves,
     and the learned maximum heart rate. §3: "Heart rate during cardio" is now "Heart rate during workouts"
     and is read while lifting too; what Fernlet keeps from the readings is named (a summary of a hard day, a
     learned maximum, marks on a lift or cardio that ran high), on the device only and out of every backup;
     the write list adds distance, climb, pauses, energy and effort, and says no route and no heart-rate value
     is written. The draft of October that said heart rate is never used to make training harder was dropped:
     a higher maximum raises the cardio zones. §6: guided runs, walks and rides outdoors are followed in the
     background and their lines kept like a walk's; a route can be deleted from its workout; opening one shows
     Apple Maps the area it covers. Reading while lifting and keeping results is a less protective use under
     §13, so it needs a fresh yes: someone who had the switch on is asked once (`GuidedHeartRateQuestion`),
     and until they agree it works as before. The effective date moves to December 20, 2026, and is reset to
     the release day just before this merges.
     And 2026-12-21 (the Apple Watch app's own location and map, watch plan steps 10 and 10b): §2 ends with "On Apple
     Watch". The passages were approved by the owner that day: what goes between the iPhone and the watch (drafted
     2026-12-19), then picks K and M on the two steps' pages, and the place. It says what the watch does with its location, that a route is deleted from the watch once the iPhone has it,
     and that the iPhone sends the watch the map near you, kept only while Fernlet is open or the workout runs. §6's
     "encrypted on this iPhone only", on the uncovered map and saved lines, now names that part as the exception (the
     owner approved the sentence as written the same day). The effective date is unchanged: it is reset to the release day just before this merges.
     And 2026-12-22 (the watch's faces, cards and Today page, watch plan step 11): "On Apple Watch" ends with three
     sentences, approved by the owner word for word on 2026-12-21 (pick L): what the iPhone sends for them, that water,
     a feeling and a breathing session logged there leave the watch once the iPhone has them, and what is never recorded
     or sent. §3's "kept on this device and never synced", on the companion's settings, now names the bedtime and
     wake-up time as the exception (owner, 2026-12-22). The effective date is unchanged.
     And 2026-12-22 ("How was the last rep?", asked after a lift in place of Easy, Good or Tough; the words approved by the
     owner that day): §2's workout details name the answer and how far a missed rep got, and keep Easy, Good or Tough for
     cardio. It is kept and synced as the answer it replaces was, and used on the device only, so no promise is weakened
     under §13. The effective date is unchanged.
     And 2026-12-23: the effective date is December 23, 2026, the day the Apple Watch work goes in for v1 (the
     owner's word that day: "Make it december 23"). No passage changed.
     And 2026-12-23 (a scanned barcode is looked up without a tap, the owner's request; the wording approved by the
     owner that day): §7's "Looking up a barcode" no longer says one tap per lookup, never automatically. What is sent is
     unchanged. Sending without a tap is less protective under §13, so it needs a fresh yes: someone who had already
     allowed Web nutrition lookup is asked once (`BarcodeAutoLookupChoice`), and until they agree the button stays as
     it was. The effective date stays December 23, 2026.
     And 2026-12-27 (pairing with a coach in person, built switched off): §6 gains "Coaches.", and §1 names pairing
     with a coach beside what puts something in iCloud and what goes phone to phone. The passage was approved by the
     owner, then changed with the owner's approval after it was checked against the code: a new iPhone knows the coach
     only if the coach list came over in a backup; pairing sends the name used nearby in Fernlet; and a planned
     workout's notes carry the coach's name as well as the ID. Unlike the friends' keys, a coach's pairing key is in
     iCloud Keychain. The effective date is unchanged.
     And 2026-12-27 (downloaded maps, off unless chosen; the wording approved by the owner that day): §6 gains "Downloaded
     maps", after "Live planes nearby"; §1 says Fernlet has no backend that holds your data, in place of none that we
     operate, and that the map files come from storage we rent; §8 says no record is kept of who downloads which maps;
     §12 says how long the maps stay. The in-app copy has no retention section, so there §12's paragraph follows the §6
     passage. On 2026-12-30 the owner approved a fuller list of when maps download, after a check against the code: a
     marked hotel, trips, flights found in the calendar, and the ground around a drive. It holds only while the bucket's request logs stay off. The effective date is unchanged here: it is reset
     to the release day just before this merges.
     And 2027-01-01 (heights on the World map, step 13; the owner: "Wording should be fine for the credits and privacy"):
     §6's "Downloaded maps" says what a region holds with its land file: "with rivers, lakes, coasts, land heights, named
     peaks and park outlines" in place of "with rivers, lakes and coasts". A land file is asked for at the same moments,
     for the same regions and in the same way as the region, so nothing else in the passage changes. The effective date
     is unchanged here, as for the entry above.
     And 2027-01-01, the same day (approved by the owner: "Yes to all six drafts, put them in"): §6's "Location and the
     map" gains two passages. On high ground the iPhone compares its altitude with the map's heights so Home can zoom
     out farther; it is worked out on the iPhone, not kept for this and never sent (`HighGround`). Where the map shows
     hiking trails, which ones were walked is worked out from the saved walk lines each time and not stored
     (`WorldTrailSteps`; trails are behind `WorldTrailsFeature`, off in shipping builds until the topographic downloads
     are on). Nothing new is kept, sent or shared, so the effective date is unchanged here too.
     And 2027-01-01, Add a place (watch plan step 10c, build steps 10 and 12; the sentence approved by the owner in the
     Add a place session that day, "Approve all"): §6's "Location and the map" gains, after the subway lookup, "If you
     search for a place to add a trail map for, the words you type go to Apple Maps when you tap Search, along with the
     area the map on that screen is showing. Fernlet keeps only the name you give the place and where its pin is." It is
     the one request that sends Apple words a person typed (`ApplePlaceSearch`; No-Tracking Wall §4a, Apple Maps, item
     8). The screen is behind `WatchTopoFeature`, off in shipping builds, so nothing is sent yet and the effective date
     is unchanged here. Still to come before that switch goes on: what a trail map holds and that a square is about
     110 km (`WatchTopoWallTests` refuses the switch until then).
     And 2027-01-01, the Apple Watch's trail maps (watch plan step 10c, build step 12; the owner, typed in the step 12
     session: "Yes to all the policy drafts, put them in"). Four passages, all about what is behind `WatchTopoFeature`,
     off in shipping builds: (1) §6's "Downloaded maps" says, after when regions download, that with Fernlet on Apple
     Watch the iPhone downloads trail maps the same way, what a square holds (land heights, trails, park edges, water
     and peaks), and that it asks for those places, a little around each (within 10 km), and any place added in
     Settings; (2) the same passage says the added places are a list on this iPhone only, never synced or backed up,
     deleted with the maps (`OfflinePlaceBook`); (3) "It could still be worked out" adds that a trail map's square is
     about 110 km where a region is about 550, and that trail maps are kept apart (a folder of their own on the host),
     so Cloudflare's records would also show that an internet address uses Fernlet with an Apple Watch (No-Tracking
     Wall §6); (4) "On Apple Watch" says the iPhone also sends the part of a trail map near you; the next sentence,
     that the watch keeps it only while Fernlet is open or the workout runs, already covers it (`WatchTopoKeeper`).
     Nothing is asked for or sent until the switch goes on, so the effective date is unchanged here.
     And 2027-01-01, the switches went on in shipping builds (the owner's word to the map orchestrator that day:
     "create a pr with everything switched on"): `WatchTopoFeature`, `WorldTrailsFeature` and `WorldPeaksFeature`.
     No word of the policy changed with them. The passages above now describe what the next release does, so the
     effective date is reset on the day that build is released. -->

**Effective date:** December 23, 2026
**Developer:** Michael Bowman Olay
**Contact:** fernletapp@gmail.com

---

## The short version

Fernlet is a private, gentle self-care companion. It is built **privacy-first, on-device by
design**. We — the developer — do not run servers that collect your health data, we do not sell or
share your data, we do not use advertising or third-party analytics or tracking, and we never do
face recognition. Most of what you log never leaves your phone. The parts that can be backed up go
to **your own** iCloud account, not to us, and the most sensitive parts are encrypted on your device
first so that not even Apple can read them.

This policy explains, in plain language, exactly what data Fernlet handles and where it goes.

---

## 1. Who controls your data

Fernlet has no backend that holds your data. Your data lives in three places, all under your control:

1. **On your device** — the default home for nearly everything you log.
2. **Your personal iCloud account** — if you turn on iCloud sync, encrypted backup or a household's sharing, or pair with a coach (Section 6). This is
   Apple's infrastructure tied to your Apple ID, not ours. We never receive a copy.
3. **Directly between phones, in person** — for the optional friend features and coaches, which work over a
   short-range peer-to-peer connection when two people are physically near each other.

If you choose Download maps, the map files come from storage we rent. It holds only maps, and nothing about you (Section 6).

When you choose to send a recipe or a workout in Messages, that copy goes to the people you
send it to (Section 6).

We, Michael Bowman Olay, do not receive, store, or have access to your health information,
journal entries, photos, memories, cycle data, friend list, or location.

## 2. What Fernlet stores on your device

Almost everything, including:

- **Health & activity you log:** meals and their nutrition, workouts, hydration, hygiene, sleep,
  and your daily wellbeing score.
- **Workout details:** for each lift you log, the sets and reps, the weight of each set when they
  were not all the same, any warm-up sets (marked as warm-ups), the weight Fernlet suggested and
  how long you rested; for cardio, the time, distance and climb of each part; when you paused; your
  optional answer about how a lift's last rep went (easy, clean, slow or missed, and how far a missed
  rep got), your optional Easy, Good or Tough answer about how your cardio felt, and your optional 1 to
  10 rating of a whole workout; and, if you chose a weight outside the suggested range, the reason
  you picked, if you picked one — too heavy, too light, equipment, pain, preference, or other. A
  "pain" answer keeps that lift's weight where it was next time instead of raising it. Fernlet uses
  your rests, those answers and the reason only on your device, to set your next
  suggestion; none of them is in your data export or in a training summary you share (Section 7).
  Your 1 to 10 rating is in both, and a workout's distance is in the training summary. Like the rest
  of a logged workout, these details sync if you use iCloud sync (Section 4). Heart-rate readings
  are never stored; the little Fernlet works out from them stays on this device (Section 3).
- **Workout settings:** your training experience, how long you have trained each lift (which Fernlet
  works out on your device from your logged workouts), the weights you have at each place you train,
  whether you want warm-up sets, any injuries and the muscles and movements you avoid, and an
  optional maximum heart rate you enter for your heart-rate zones. That maximum heart rate, and
  a higher one Fernlet learns from your hard cardio (Section 3), are kept on this device only: they
  are never synced, and **Delete Everything** removes them. Turning off **Share with Health** erases
  the learned one too.
- **Journal entries** and the gentle reflections derived from them.
- **Memories** — short notes Fernlet keeps so it can respond to you thoughtfully over time. A
  memory drawn from a journal entry never holds your words: it keeps only that entry's mood (for
  example "bright" or "hard"), or — if the on-device AI helper is on — a short summary the
  on-device model writes in its own words (Section 7).
- **Your companion's appearance, wardrobe, coins, and milestones.**
- **Cycle/period tracking**, if you use it.
- **Photos** you add to your private album.
- **App settings and preferences.**

Sensitive categories — **period/cycle data, journal text, Worry Box notes, and any
intimate-activity notes** — are stored in an **encrypted, sealed store** on your device. These
sealed categories are walled off inside the app so that on-device AI and any networking code cannot
read the raw data.

**Sensitive memories** — the private observations Fernlet infers about your patterns so it can
respond gently — **never leave this device in any form**. They are not synced to iCloud and are not
part of any backup (neither the optional encrypted backup nor your phone's own device backup), and
they are protected by your device's file encryption. On a new or restored phone, Fernlet works them
out again from the logs on that phone.

The key that opens the sealed store is locked to **this device's security hardware** (the Secure
Enclave). That means sealed data cannot be recovered on any other device — or on this device after
it has been erased, reset, or replaced — from any device backup, **even with your correct app
passcode**. The only way sealed data can follow you to a new phone is the opt-in encrypted sealed
backup described in Section 4. If the sealed store can no longer be opened on this device, the app
tells you so plainly instead of failing silently.

Separately, your phone's own **device backup** (iCloud Backup or a computer backup): for new
installs, Fernlet's local data files — the sealed store and your local history database — are
**excluded from device backups by default**. If you were already using Fernlet before this default
existed, the app asks you once, plainly, which you prefer. You can change this at any time with the
"Include local data in iOS backup" toggle in Settings → Privacy & Data. That toggle does not cover
photo files (see Section 5). Some files are kept out of device backups whatever it says — among
them your sensitive memories (above) and the file of daily readings Fernlet takes from Apple Health
(Section 3 names the one Health-derived file that is not).

**On Apple Watch.** If you use Fernlet on Apple Watch, your iPhone sends it today's workout, and the watch sends back what you did. They talk directly to each other, not through us. A workout you finish without your iPhone stays on the watch until your iPhone has saved it, and is then removed from the watch. During a run, walk or ride outdoors that you start on the watch, it uses your location to measure the distance, climb and route, and to guide you back to the start if you ask. The route goes to your iPhone, which keeps it only if "Save new routes" is on, and is deleted from the watch once your iPhone has it. When you open Fernlet on the watch, or during a workout outdoors, your iPhone sends the watch the part of your map near you, with your worn paths there, so the watch can draw it. If your iPhone has a trail map of that ground, it sends the part near you as well. The watch keeps it only while Fernlet is open or the workout runs. Outside a workout, the watch uses your location only to show where you are on the map, to ask your iPhone for the part near you, and to notice when you leave a place, and keeps none of it. Your routes and places stay on your iPhone. For the watch face, the Smart Stack and the Today page, your iPhone also sends the watch your companion's name, look and how it's doing, today's water, whether today is a rest day, your bedtime and wake-up time, and how Fernlet addresses you; the watch keeps only the latest. Water, a feeling or a breathing session you log on the watch goes to your iPhone and is removed from the watch once your iPhone has it. Grounding is never recorded, and your cycle, intimacy log, journal text, calories and body weight are never sent to the watch.

## 3. HealthKit (Apple Health)

With your permission, Fernlet **reads** the following from Apple Health to reflect your day. You
share each kind separately — in Settings → Health, or when Fernlet asks at the moment a feature
needs it — and Fernlet reads a kind only while it is shared:

- **Workouts & activity:** workouts, including ones other apps saved to Apple Health, and the effort
  rating of a workout (yours, or Apple Watch's estimate), which Fernlet reads only to tell a light
  session from a hard one and does not keep; step count; active energy; and exercise minutes.
- **Body signals:** sleep analysis (including sleep stages), resting heart rate, and heart-rate
  variability — plus respiratory rate and sleeping wrist temperature if you turn on "Notice body
  tension".
- **Heart rate during guided workouts:** only if you turn on "Heart rate during workouts" in Workout
  setup, and only while you do cardio or lift in a guided workout, including the rests between sets
  (see below).
- **Mindfulness:** mindful minutes.
- **Body measurements:** your age, sex, height, and weight, for your nutrition targets.
- **Cycle tracking** and **intimate logging**, if you use them: your cycle observations and
  sexual-activity events.

Fernlet **writes** to Apple Health only what you log yourself, only in the categories you have
separately granted — Apple asks per category, and declining any one of them simply turns that write
off — and only while Fernlet's own **Share with Health** switch is on and that kind of data is
shared in Settings → Health. With either off, Fernlet writes nothing to Apple Health. Fernlet asks
about workouts at most once, the first time you log or start one, and never again once you decline
or turn Health off in Settings. If a later version adds a new kind of workout data, Apple Health asks
you about that kind once. You can share workouts in Settings → Health at any time:

- **Workouts** you log, so they count toward your Apple activity rings,
  with their distance, climb, pauses and energy, and the 1 to 10 effort you gave, when there are any. Never your route, and
  never a heart-rate value.
- **Cycle data**, if you use cycle tracking: menstrual flow, basal body temperature,
  cervical mucus quality, ovulation test results, and spotting. These are the clinical samples of
  your cycle, and they go to Apple Health so your own Health app shows a complete Cycle Tracking
  picture. **The notes you write about your cycle are not among them** — those stay sealed and
  encrypted on your device (Section 2).
- **Sexual activity**, if you use intimate logging: the event and, if you record it, whether
  protection was used. Your notes stay sealed on your device.
- **Mindful minutes**, when you finish a breathing session.
- **Height and body mass**, from the body profile you enter, when body measurements are shared with
  Health.

Fernlet **never** writes your journal text, your mood, your hydration, or your hygiene log to Apple
Health. When you remove a workout or delete a cycle day in Fernlet, Fernlet also removes the copy it
wrote to Apple Health — even while sharing is off, since removing adds nothing to Apple Health. It
can only ever remove samples Fernlet itself wrote.

**Nothing Fernlet reads from Apple Health is stored in iCloud by Fernlet** — not in iCloud sync, not
in the encrypted backup, and not in your phone's device backup. Your steps, energy and exercise minutes, sleep and heart readings,
mindful minutes, the workouts other apps saved to Apple Health, and the age, sex, height and weight
Fernlet reads for your body profile stay on the device that read them, in a device-only file that is
also excluded from your phone's device backup. If you use Fernlet on more than one device, each one
reads Apple Health for itself. Turning off **Share with Health**, or deleting everything, erases that
file.

If you turn on "Notice body tension", the 60-day history of heart-rate variability, resting heart
rate, breathing rate and wrist temperature it compares against is kept the same way: on this device
only, never synced, and excluded from its device backup. Turning that setting off, or deleting
everything, erases it.

**Heart rate during guided workouts (off by default).** If you turn on "Heart rate during workouts",
and Fernlet's workout sharing with Apple Health is on, Fernlet runs an Apple Health workout session
while you do cardio or lift in a guided workout. It reads your heart rate live from a heart-rate
sensor paired with your iPhone. During cardio, Fernlet shows the latest reading against the part's
target zone — on the workout screen, and on the Lock Screen and in the Dynamic Island while the run
lasts — and, if you also turn on "Zone nudges", gives a light tap when it has stayed outside the
zone for half a minute. While you lift, it shows no number. If your heart rate stays very high twice
in one workout, Fernlet suggests a longer rest or a lighter weight.

Fernlet holds the readings in memory only: they are never saved to your records, never synced, and
never included in an export, and Fernlet writes no heart-rate value to Apple Health. It keeps only
what they showed: for a day when hard cardio took you above your maximum, the date, the highest rate
you held, for how long, and the maximum in use; a higher maximum, if three such days agree; and
a mark on a lift where your heart rate stayed high, or on cardio that ran above its target. These are
kept on this device only: never synced, never in your phone's device backup, and never in an export
or a training summary. Turning off **Share with Health**, or **Delete Everything**, erases them, and
deleting a workout erases its marks. Turning off only "Heart rate during workouts" stops new ones.

When the cardio or lifting ends, the session's own workout record is discarded, so the workout
appears in Apple Health once, as the one you log; Apple Health keeps the heart-rate readings your
sensor recorded, as it does for any workout app. Both switches are kept on this device and never
synced.

Health data accessed through HealthKit is used only on the device that read it, to compute your
companion's state, your derived trends, your nutrition targets, and your workout suggestions. It is
**never** used for advertising, never sold, and never shared with us or any third party. Your daily
wellbeing score, your companion's state, the coins you earn for an active day, and today's training
readiness are Fernlet's own results, worked out partly from these readings; if you use iCloud sync
they sync with the rest of your app data, while the readings themselves never do. Deleting Fernlet
does not delete samples Fernlet wrote to Apple Health — remove those in the Health app if you wish.

**Workout suggestions.** Fernlet's workout planner uses these readings too, on your device. Your
sleep, resting heart rate and heart-rate variability over the last few days set today's training
readiness — whether today suits light, moderate or hard training — which shapes the workout Fernlet
suggests. When a lift stops progressing, your sleep over the last two weeks (from your own sleep log
first, then Apple Health) is one of the things Fernlet checks before suggesting what to change. And
your age and resting heart rate set the heart-rate zones guided cardio aims for, unless you enter
your own maximum heart rate. If you use "Heart rate during workouts", hard cardio above your maximum
on three different days can raise that estimate, and your zones with it; Fernlet tells you, and
you can undo it. If you entered your own, Fernlet only suggests a higher one. A lift or cardio where
your heart rate ran high doesn't get harder next time.

**Your companion's feelings.** Your companion also shows how it feels right now — happy, sad, tired,
sleepy, hungry, thirsty and a few more. Fernlet works each feeling out on your device, moment to
moment, from things the app already holds: the mood tag on today's journal entry or check-in, how
long it has been since you logged a meal or some water, the bedtime you set, a friend's heart, a
recent pet, and — only if you turned on "Notice body tension" — that reading. A feeling is never
saved to your records, never synced to iCloud, never shown to friends (they still see only thriving,
okay or struggling), and never included in an export. The Home Screen widget can show seven of these
feelings (happy, sad, tired, sleepy, asleep, hungry and thirsty); to do that, the app keeps a short list of
today's feelings in the file it shares with the widget on your device, which **Delete Everything**
removes. Lock Screen widgets show only your companion's daily state, never a feeling, except
asleep, which shows nothing about your day. You can turn
the hunger and thirst cues off, and set your companion's bedtime, in Settings → Appearance →
Companion feelings; those settings are kept on this device and
never synced, though your bedtime and wake-up time also go to your Apple Watch if you use Fernlet there.

## 4. iCloud sync and encrypted backup (optional, you choose)

During setup you choose whether to keep your data **only on this device** or **sync it to iCloud**.

- **iCloud sync (optional):** If enabled, your core app data (meals, the workouts you log in
  Fernlet, hydration, hygiene, the sleep you log yourself, scores, settings, derived signals, core
  memories, your friends list, and a log of your recent in-person sessions) is synced to **your own
  iCloud private database** using Apple's CloudKit. Your friends list holds the display names and
  public keys of the friends you added in person, when you added and last saw them, and any block or
  report you made; the session log records which friend, when, and what kind of item was sent or
  received — never the item itself. **Nothing Fernlet reads from Apple Health is part of this sync**
  (Section 3), and neither are your sensitive memories (Section 2). Journal **text** is not part of
  this sync: the days and structure of your journal sync, but the words you wrote are sealed on your
  device and leave it only as ciphertext, through the opt-in encrypted backup below.
  Core memories never hold your journal text either: a memory drawn from a journal entry syncs as
  the entry's mood or, if the on-device AI helper is on, as a short summary the on-device model
  wrote, which Fernlet checks is not a copy or an excerpt of your entry and uses no clinical
  language — though, being a summary, it does say what the entry was about. This is associated with
  your Apple ID under Apple's standard privacy model. We cannot see it. You can turn this off or
  delete the cloud copy at any time in Settings → Privacy & Data. Deleting the cloud copy never
  deletes your local copy or your Apple Health history.
- **Encrypted sealed backup (separate, off by default):** You may separately opt in to back up
  **period data**, **journal entries**, **intimate logs**, **your passport** (its stamps, trips and
  flights) and/or **your own photos** (see §5).
  Before this data leaves your device it is encrypted
  with a key derived from a dedicated backup key (AES-256-GCM). Apple stores only unreadable
  ciphertext. Because the key lives in your iCloud Keychain, **if you permanently lose access to your
  iCloud Keychain on all your devices, this encrypted data cannot be recovered** — unless you made
  a recovery code. You are told this when you enable it. Period-data backup is a deliberate,
  clearly-warned opt-in because of the sensitivity of that information. **Recovery code
  (optional):** in Settings → Privacy & Data you can make a 12-word recovery code. Fernlet shows the
  words once and keeps no copy of them; it stores in your iCloud private database only your backup
  keys sealed so that only those 12 words can open them (HPKE with X25519 and ChaCha20-Poly1305). If
  iCloud Keychain is lost, typing the words reopens your encrypted backups. The code opens backups
  only, never your Fernlet passcode, and making a new code stops the old one working. If you lose
  both the code and iCloud Keychain, no one can open the backups, including us. Delete everything
  removes these sealed keys with the rest of your iCloud data. Because the sealed store's key is locked to this device's
  security hardware (Section 2), this opt-in backup is the **only** way the sealed categories can be
  recovered on another or an erased device — without it, sealed data is unrecoverable off this
  device, full stop. The journal, period-data and intimate-log parts of this backup
  work with or without a Fernlet passcode. Sensitive memories
  are never backed up, by design; if you had switched on the former encrypted backup of sensitive
  memories, Fernlet deletes that copy from your iCloud automatically. And notes you let go of in the
  **Worry Box** are deliberately excluded from every backup — they exist only on this device and do
  not survive a device erase.

## 5. Photos

Photos are stored **encrypted in the app's private storage** and are **never** sent to any server or
to any AI service. The only analysis of a photo happens on your device, and only to log food.
Apple's Vision framework reads a barcode or a nutrition label in a photo you take or choose for that.
If the on-device AI helper is on and you ask Fernlet to identify a meal from a photo, Apple's
on-device AI model (on iOS 27 and later) or its Vision framework suggests what food that one photo
shows, using the name you typed for it if you gave one and, when you are at a place Fernlet already knows or a restaurant you just arrived at, that place's name and up to five meals you logged there. You review the suggestion before anything is
logged. The photo, the name and the place never leave your device for this, not even to Apple's Private Cloud
Compute. **By default they are also never uploaded to CloudKit** — they leave
your phone only inside your standard iCloud **device backup**, through the app container (the same
way other app files are), unless you turn Fernlet off in your device's iCloud Backup settings. Note
that the app's own "Include local data in iOS backup" toggle (Section 2) does **not** cover photo
files — only that system-level switch removes photos from device backups.

There is exactly **one exception, and it is off unless you turn it on.** If you switch on
"Sealed backup for your photos" in Settings → Privacy & Data, your **own** meal, recipe and
gym-progress photos are backed up to **your own iCloud private database**. Each photo is encrypted
on your device before it leaves (AES-256-GCM, under a key derived from the same dedicated backup
key), so Apple stores only unreadable ciphertext — and it is still never sent to us and never sent to any AI.
Photos **friends have shared with you** are never part of that backup.

Once that backup has actually stored your photos, Fernlet **locks their encryption key to this
device**, so future device backups can no longer open them. The lock protects only backups made
*after* you turn it on — a device backup made *before* still carries a working copy of the key.
The lock is permanent, and from then on the encrypted photo backup is the route by which those
photos come back on a new phone. You are told this before you turn the backup on, and there is a
separate, clearly-warned way to lock them to this device *without* the backup if you prefer the
protection to the recovery.

You may explicitly export an individual photo to your system Photos library with a "Save to Photos"
action — that is a one-time export you initiate, not automatic sync. Fernlet does **no face
recognition**, and apart from the food-logging reads above, no analysis of your photos.

## 6. Identity keys, friend features and households

To support optional in-person friend features, Fernlet generates a cryptographic identity for your
device on first launch. The keys are stored in your device's Keychain and never sync to iCloud
Keychain — a new phone starts with a fresh identity, and you re-add friends in person. Your
**public key** is the only persistent identifier shared with friends; your private keys never
leave your device.

By default the friend features work **only when two people are physically near each other**, over a
short-range, encrypted, peer-to-peer connection — no friend server, and no remote friend activity.
When a session is live, Fernlet may ask iOS for a short spell of background time so the connection
survives you leaving the app; that continuation uses your local network and some battery,
iOS may refuse or end it at any time, and nothing already saved is lost when it does.
**Meeting someone new by tapping phones.** With **Connect by tapping phones** on (Privacy & data, on by
default), Fernlet listens only while Home or Friends nearby is on screen and the app is open. Before
anyone says yes, your phone sends only short-lived random codes that change every time you open one
of those pages and at least every 15 minutes, so a phone nearby cannot follow yours or match it to a
later connection. When another Fernlet on one of those pages is within about 3 m, both phones show
"Someone with Fernlet is close" — so a nearby person whose phone is also on one of them
can tell you use Fernlet. Only when you hold the phones together does each phone see the other's name and companion, and your public key is shared only after
you both tap **Start hangout**. Turn the switch off and phones coming together do nothing.

**Sharing a recipe or a workout in person.** Before you share, nearby phones see your name only if they belong to friends you added, which recognize yours by rotating codes only the two of you can work out; anyone else sees no name. Turn on **Show my name to everyone** (Nearby friends, off by default) to let every nearby Fernlet see it.

When you add a friend in person, your devices exchange your display names, public keys, avatar
appearances, and a **fuzzy** wellbeing vibe (e.g. "thriving," "okay," "struggling"). Friends **never**
see your numeric score, your goals, your cycle information, or any raw health data. You can send
"hearts," share recipes and finished workouts, and share custom companion clothing with nearby friends. All of this stays
device-to-device.
Fernlet keeps a few records of your time with friends: the hearts you've sent and received, each friend's vibe and look from when you last met, how often you see each of them, the group activities you've hosted or joined, the reports you and your friends have made, who was at your last hangout, and, for up to 7 days after a hangout, the people you haven't yet said whether to keep as friends. These stay on this iPhone, apart from the reports passed on to friends you meet (Section 9): they are never synced or put in a backup, and Delete Everything erases them. Your friends list, your connection log and the names of friends who designed clothes you own are different: they sync to your own iCloud if you turn on iCloud sync (Section 4). Photos friends shared with you stay on your photo wall, and in your device backup, until you delete them, even after Delete Everything. Hangout photos you haven't chosen yet also stay only on this iPhone. They are never synced or put in a backup, and they keep waiting for your choice, even after Delete Everything.

There are two **optional exceptions**: hearts delivered later, which is off unless you turn it on, and a household, which exists only if you join one. If you switch on
**Deliver hearts later**, a heart you send to a friend you already added in person is sealed end to end
and left in a shared iCloud drop-off area under a rotating, meaningless tag, so their phone can pick
it up later. Only sealed hearts go there — never your own data, and nothing that names either of you.
We cannot read them. Turning the setting off deletes the ones still waiting.

**Living together: households.** You can join a household with up to seven people you live with. Everyone joins in person, and nobody can add you from afar. Joining shares only your name and how your companion looks: you choose which recipes and products to put in.

These sync between the household's devices through iCloud, sealed on your device first so that only the household can open them: recipes you put in and the versions you share, with your name on them; ingredients, scanned products and foods you made by hand, with your name on them, but not when you scanned them or how much you had; the grocery list and the household's basics, apart from items under Just you; the home gym's equipment; and the house with its plants and pets; and how your companion looks. We cannot read them, and Apple stores the household's copies only in sealed form. Apple can tell which accounts share a household, and when something changes, but not what it is.

These pass only when you are together, device to device: dishes put on the table, leftovers you don't mark Mine, and joining a walk. A dish shows its recipe, who cooked it and when. A walk you let people join shows your name and that you are walking, to household members and hangout friends close by. While Catch up in person is on and Fernlet is open, someone close by with the right tools could tell that your device is in a household, and for up to 15 minutes which devices near it belong to the same one, but not whose they are, which household it is or what passes between them.

The household never sees what you ate or how much, whether you logged a meal, your goals, scores, workouts, health data, journal, cycle or map, or whether you are home. If you turn it on, a pet can show that it had a walk today. That line syncs through iCloud with the pet, with no name, time or route; in a small home, others may still work out who went. If you plan or cook with a recipe someone else put in, its name is saved with your own data. If you log a product someone else put in, or use it in a recipe, its name and numbers are too.

Your Just you list, your Mine leftovers and whether you've answered "Have some?" go only to your own devices, through your own iCloud, if iCloud sync is on. Who you've blocked in a household goes to your own devices the same way, sealed, even with iCloud sync off, or directly between them when they're near each other.

When you leave, nobody is told. What you put in stays with the household, and you keep a copy of every recipe. Turn any part off for this device in the household's page.

**Separately from the friend features: sharing a recipe or a workout in Messages.** Fernlet
includes an iMessage app. When you open it in a Messages conversation, it lists the recipes, upcoming planned workouts and workouts you finished in the last two weeks that the Fernlet app has prepared for it — a list Fernlet keeps in storage on
your phone that only Fernlet and its extensions can read, and which never contains your journal,
cycle or intimate data, health readings, photos, friends, or location. When you pick one and send
the message, the card carries that item to everyone in the conversation
through Apple's Messages service, under Apple's privacy terms and not through any server of ours:
for a recipe, its name, servings, ingredients with their amounts and macros, steps, any notes you
wrote on it, and — if you made it in parts, like a salad and its homemade dressing — the name of
each part; for a workout, its name, exercises, sets and reps, its day and any notes you wrote on it if it's a planned one, and the weights you lifted only if you chose to include them. Your notes on a finished workout, its effort, calories, heart rate and the day you did it aren't included. Anyone in the
conversation, and anyone they forward it to, can read what the card carries; we never see it, and
Fernlet cannot take it back once sent. A card you receive is only a suggestion: nothing is saved
until you open it in Fernlet, review it, and confirm.

**Coaches.** If you pair with a coach in person, Fernlet keeps a pairing key for that coach, one per coach. Unlike the keys for friends, this key is stored in iCloud Keychain. A new iPhone signed in to your Apple Account still recognizes your coach if your coach list comes over too, in a device backup with "Include local data in iOS backup" on. Apple encrypts iCloud Keychain end to end; we cannot read it.

Fernlet also keeps a short list of your coaches on your phone: each coach's name, an ID and the day you paired. This list is not synced to iCloud. It is part of your device backup only if "Include local data in iOS backup" is on.

A plan a coach hands you becomes planned workouts in your calendar. Each one carries that coach's ID (a random identifier, not a name), and syncs with your workouts if iCloud sync is on. Their notes also say your coach's name. Both stay on those workouts after you remove the coach.

A coach can hand you plans and recipes. They never see your journal, periods, intimacy, friends or places. Pairing sends your coach's device only the name you go by nearby in Fernlet ("iPhone" if you haven't set one) and a pairing key.

**Location and the map.** Location is optional. If you allow it, Fernlet uses it on your phone to
place your companion on the map and to uncover the map as you go, and, as before, for gentle
weather-based prompts and, if you choose, to tag an in-person group activity. What Fernlet keeps is
a coarse record of the parts of the map you have uncovered (cells about 35 m across) and, while
"Save new routes" is on, the line of each walk you record yourself and of each guided run, walk or ride you take outdoors, plus where your workout spaces
are if you ask it to remember them. The record also marks, more lightly, the ground you only drove or rode past, and Delete map history removes it with the rest of your map. While a walk you started or a guided workout outdoors is under way, Fernlet also keeps its line so far, so it isn't lost if Fernlet closes; that copy is deleted once the walk or workout is logged, or, if your iPhone was locked then, when you next open Fernlet.
All of it is encrypted on this iPhone only, apart from the part of your map near you that goes to your Apple Watch if you use Fernlet there ("On Apple Watch", above): never synced, backed
up, exported, shared with friends (apart from a road trip's road, below), given to the AI or sent to us,
and you can delete it at any time in Settings → Home map. You can also delete one route from its workout in Move. A guided workout's distance and climb are part of the workout you log, so they stay with it, sync if you use iCloud sync, and go to Apple Health if you share workouts. Its line never syncs and never goes to Apple Health.
The one exception is your passport: its stamps, trips and flights go in the passport's own sealed backup if you use it.
Fernlet uses location in the background only during a walk you started or a guided run, walk or ride outdoors, or if you turn on the optional background mapping, which notes the places you stop at and, while
you're driving or riding, the road you take; to notice a trip starting, it asks iOS to tell it when
you leave a place, then checks for a couple of minutes. It checks the same way when you close Fernlet while you're on the move.
If that check finds you walking, it keeps following your walk so the map uncovers along it, and stops a few minutes after you stop. If you turn on the tracker diary in Settings → Home map, Fernlet keeps for 48 hours a list of what background mapping did and when (that it woke, checked, or followed a walk or a drive, and how many location readings it got), with no places in it; it is encrypted on this iPhone with your map, never leaves it, and is deleted with your map history or when you turn the diary off.
If you turn on background mapping, Fernlet also counts how often you pass along each part of the map, by road, rail or water, and when you last did, so the roads, railways and ferry crossings you use most can show on your map and fade when you stop using them; it is encrypted on this iPhone with the rest of your map and deleted with it. It also keeps each ride (the day, when it started and ended, and the way it went) until you forget it or clear your map, so you can change or forget one ride. A ride with no GPS, such as a subway, is worked out afterwards from the gap in GPS and your iPhone's motion data, and kept as a straight dotted line between where the GPS stopped and where it came back; it uncovers nothing, and you can forget it like any ride. If you turn on background mapping or Log my bike
rides, Fernlet uses your iPhone's motion data to tell when you're walking, riding in a car, on a train, bus or boat, or cycling, on this
iPhone only, so your trips map properly and, with Log my bike rides on, your bike rides are logged as
exercise; it never keeps the motion data itself. To tell when you're driving, it also notes
the Bluetooth audio devices your iPhone is connected to during a drive, on this iPhone only: it keeps a
scrambled tag for each, and the name only of a car it learns or you confirm is yours.
If you start or join a road trip with friends you're with, Fernlet shares with them, in person over the
same direct connection as a hangout, the road you drove together and the photos you took on the trip,
and their phones share theirs with you. Each person gets only the stretch they were there for. It's kept
on each iPhone like the rest of your map and photos, and a friend's trip photos sit on your map where
they were taken. Nothing goes through a server. The map itself is drawn by Apple Maps,
which receives the area on your screen in order to send its map images, under Apple's privacy terms;
it never receives your map history or the lines of your walks and workouts. When you open a workout's route, that area is the one the route covers. Location is never attached to your identity for
us.
On high ground, Fernlet compares your iPhone's altitude with the map's heights, so the Home map can zoom out farther. This is worked out on your iPhone. The altitude is not kept for it and is never sent. Where the map shows hiking trails, Fernlet works out which ones you have walked from the walk lines already saved on your iPhone. That count is worked out again each time and is not stored.

With Where you've been in Private, Fernlet also keeps a rolling 30-day timeline of the places you
stopped at, collected while Fernlet is open and, if you turn on background mapping, through the day.
It also keeps a list of Places you return to, which holds only a visit count, never dates.
A small summary on this iPhone, never synced or backed up, keeps each place's kind or your own name for it, the day you were last there and a recent visit count, so Home can gently suggest a place you haven't visited in a while.
By itself, Fernlet keeps only everyday places: food and drink, gyms, parks, beaches and campgrounds.
Any other place is kept only if you add it yourself, and places like doctors' offices, lawyers or
therapists are never named for you.
When you take a photo with the camera on your own at one of those everyday places, Fernlet keeps
where it was taken, so the photo can sit on your map; anywhere else, it keeps no place.
You can put a photo on the map yourself.
All of this is encrypted on this iPhone only: never synced, backed up, exported, shared,
given to the AI or sent to us.
You can delete a day, a photo, or all of it, at any time.
If you mark a place as your home (up to two) or as a hotel you stay at, Fernlet keeps it,
encrypted on this iPhone only and never in a backup, to uncover the map around it and to welcome
you back when you return; it stays until you remove it in Settings › Home map.
When you log a meal at a place Fernlet already knows, such as your home, a place you asked it to remember, a place you eat or a workout space, it keeps the meal's name with that place so it can offer the meal there again.
It keeps no time or day with it.
When you log a workout at a gym you asked it to remember or at a workout space, it keeps which workout it was, so the map can pick that place's building.
Like the rest of your places, this stays sealed on this iPhone and is never synced, backed up, exported, shared, given to the AI or sent to us.
If you add the map widget, Fernlet gives it a picture of the map around you, with your marked places, saved trails, and the paths and roads you use most, on this iPhone only and never in a backup; the history of where you've been stays sealed in Private, apart from that small summary for Home, and the widget's copy is deleted whenever you delete your map history.

To name a place you stop at, or to offer a meal or a workout where you've stopped, or to check where
a photo you take on your own was taken, Fernlet asks Apple Maps what is near you, only while Fernlet is open. For a place you return to, Fernlet
keeps Apple's reference to it and, for a place to eat or a gym, its own word for the kind of building to draw, such as café or gym, never Apple's name or details.
It asks Apple Maps about the place again, by that reference, when you look at your places or your map.
When a drive ends, Fernlet asks Apple Maps which places are nearby, so it can offer things like checking in at a hotel, logging a meal at a restaurant or starting a workout at a gym; only that location is sent, with nothing about you attached. When you tap a subway ride on your map, Fernlet asks Apple Maps for the stations near its two ends, in the same way. If you search for a place to add a trail map for, the words you type go to Apple Maps when you tap Search, along with the area the map on that screen is showing. Fernlet keeps only the name you give the place and where its pin is.

**Airports and flights.** With Airports and flights on, Fernlet notes the airports you visit and the flights you take from your location, and keeps them in your passport, encrypted on this iPhone and carried only in the passport's own sealed backup if you use it.
If you add past flights from a Flighty export file, Fernlet reads the file on this iPhone and keeps only each flight's date, airports, gate times, aircraft type and tail number; it doesn't keep the file and never contacts Flighty. The aircraft type and tail number stay in your passport, encrypted on this iPhone, so the map can point out a plane you've flown on and the passport can stamp each type you've flown.
If you turn on Flights from Calendar (iOS asks for full access to your calendar), Fernlet reads your calendar's events on this iPhone to find flights, keeping only each flight's date, airports and times, plus a scrambled tag so it won't add an event twice, and dropping booking codes, links and notes as it reads; it never opens a link or changes your calendar.
It looks from two days back to 60 days ahead each time you open Fernlet, and once further back when you turn it on. A flight it finds counts as yours only once Fernlet sees you take it or you add it yourself; then it draws your routes and fills the passport's Flights page, but never stamps an airport or uncovers the map. A flight that's only in your calendar, like a friend's you're picking up, stays planned and is let go a couple of days after it leaves.
Sprout's memory can note which city you travelled to, so the AI on your iPhone can mention it; only the city and the day, never the airport, times or where you were.

**Live planes nearby (off by default).** If you turn on Live planes nearby, then while the map is open Fernlet asks adsb.lol, a community flight tracker, for the planes in the area the map shows. adsb.lol receives that area, rounded to a fixed grid about 55 km across, and your internet address, under its own privacy policy; nothing else about you is sent. Fernlet asks at most once every 30 seconds and 400 times a day, only while the map is in front, keeps nothing about the planes, and never adds them to your passport.

**Downloaded maps (off unless you choose them).** If you choose Download maps, in setup or in Settings, Fernlet downloads detailed map regions, with rivers, lakes, coasts, land heights, named peaks and park outlines, as you need them: around your home or a hotel you've marked, where your flights and trips are going, including flights found in your calendar, and around you and ahead of you on a drive. If you also use Fernlet on Apple Watch, your iPhone downloads trail maps for it in the same way: map squares with land heights, trails, park edges, water and peaks, for those places, a little around each, and any place you add in Settings. The places you add for trail maps are kept in a list on this iPhone only. It is never synced or backed up, and deleting your maps deletes it. The map files come from storage we rent from Cloudflare. Your iPhone works out which regions it needs, and the request carries no name, account, device identifier or location. Cloudflare sees your internet address, the time and a meaningless file name. The files are encrypted, and Cloudflare isn't told which region you downloaded.

It could still be worked out. Every copy of Fernlet can read the maps, so someone who took the app apart and had Cloudflare's records could match a file to its region, an area about 550 km from north to south, or about 110 km for a trail map. Trail maps are kept apart from the other maps, so those records would also show that an internet address uses Fernlet with an Apple Watch.

We keep detailed request logs switched off. Cloudflare's reports show us totals, such as downloads by country. If its protection blocks or flags a request, we can also see that request's internet address and file name for about a month. We use that only to stop abuse.

You can turn this off at any time and delete the maps you downloaded. With it off, Fernlet uses its standard maps and asks Cloudflare for nothing.

## 7. Artificial intelligence

Fernlet's AI features (for example, suggesting a workout or reflecting on a
journal entry) run **on your device** using Apple's on-device models. Your journal text, memories,
health data, photos, period data, and friend data are **not** sent to any external AI service. With
the AI helper on, Fernlet may summarize a journal entry in a few words for your Core memory — on your
device only, and never as a copy of your entry; with it off, Core memory keeps only the entry's mood.

Some optional convenience features may look up **non-personal reference data** from public sources —
for example, fetching the nutrition facts for a packaged product or a recipe you're importing. Those
lookups send only the minimal query needed (such as a product name, a recipe URL, or a product's
barcode number) and never attach your identity, health data, or any sensitive information.

**Reading a post you share from Instagram or TikTok.** When you share a post from Instagram or TikTok to Fernlet and the share doesn't already include the recipe, Fernlet asks that site for the post, once, to read its caption. If the recipe isn't there, it may also fetch the post's pictures, which are read on your phone and then discarded, or, for a TikTok video, the text of what is said in it. The site sees your internet address and which post was asked for, as it would if you opened the link in a browser, with no cookies, no login and nothing that identifies you. Fernlet never does this in the background.

When a recipe you import is in another language, Apple's translation on your iPhone can translate it. The recipe's text stays on your iPhone. Apple may collect which languages were used and that Fernlet asked, but not the text.

**Looking up a barcode (off by default).** When a barcode you scan isn't one Fernlet recognizes,
Fernlet can look it up on **Open Food Facts**, a free, open food database run by a non-profit. The
first time, Fernlet asks for your permission; once you allow it, it looks up each barcode it doesn't
recognize as soon as you scan it. It is the same
**Web nutrition lookup** permission that lets a typed product search go to DuckDuckGo (in Settings →
AI & data sources; it works only while the on-device AI helper is on), so allowing one allows both,
and turning Web nutrition lookup off stops both. Only the barcode's number is sent, along with the
app's name and version; like any website, Open Food Facts also sees your device's IP address, under
its own privacy policy. What it finds is shown to you before anything is saved, and a product you
keep is stored as one of your own foods — on your device, and in your iCloud sync if you use it —
marked "Data from Open Food Facts (ODbL)", because Open Food Facts publishes its data under the Open
Database License. Each lookup is noted only on your device, in the AI activity log.

Fernlet does not use AI to generate mental-health diagnoses or clinical labels, and it filters such
language out of anything it stores.

**Copying a training summary for an outside assistant (off by default).** There is one place where
you can deliberately take your data to an AI service Fernlet has no relationship with. If you turn
on **Manual plan exchange** in Settings, "Share with a trainer" on the Move tab gains a button that
copies a training summary — your workouts, macro targets and recent meals, equipment, the
muscles and movements you avoid, and the workouts you've already planned for the coming weeks —
to your clipboard as plain text, so you can paste it into an assistant of your choosing and
paste the workout plan it writes back into Fernlet.

This is off unless you switch it on, and Fernlet still sends nothing anywhere: the copying and the
pasting are both actions you take. The copy is marked device-local, so it is not shared to your other
Apple devices through Universal Clipboard. But once you paste that text into another app, that app has it,
under its own privacy policy and not ours — Fernlet cannot reach it or take it back. The summary
never includes your journal, period or cycle data, intimate data, photos, friends, location, or
your private keys. A plan you paste back is shown to you day by day, and checked against the
muscles and movements you avoid, before anything is added to your week. A plan can also change
or remove workouts you had already planned; you see every such change, before and after, before
accepting it. Nothing you have already logged is ever altered.

## 8. What we do NOT do

- We do **not** sell, rent, or trade your personal data.
- We do **not** use third-party advertising, ad networks, or cross-app/cross-site tracking.
- We do **not** embed third-party analytics SDKs that profile you.
- We do **not** perform face recognition or biometric identification of people in your photos.
- We do **not** operate a server that collects your health or journal data.
- We do **not** keep a record of who downloads which maps.
- We do **not** require an account or a login to use the app.
- We do **not** hold a master key or any recovery backdoor. We cannot bypass or remove your app
  lock for you, and we cannot recover your sealed data — nobody can, not us, not Apple, not any
  future owner of the app. The only recovery route is the encrypted sealed backup you may opt
  into (Section 4).

## 9. User-generated content and safety

If you create custom companion clothing and share it with friends in person, that content is
governed by our in-app rules against objectionable content. You can **report** and **block** content
and the people who share it; reporting hides the content on your device and blocks that person, and
Fernlet keeps an on-device record used to limit abusive sharing. Because sharing is peer-to-peer,
moderation works device to device: when you report an item, a signed record of that report — the
item, the reason, the maker's key and your key — is passed to friends you meet in person so their
devices can hide repeatedly reported content. The maker you reported is one of those friends, so a
report is not anonymous to them. It never reaches us or any server.

If several friends report items you shared, your own shop pauses for 30 days, and the app shows
how long is left. A record of the pause stays on this device — even after **Delete Everything**,
and even if you reinstall Fernlet — until the pause ends. It keeps only coded references to the
reports behind it, never the reporters' names or keys.

The full content rules are shown in the app, and use of the app is governed by Apple's standard
Licensed Application End User License Agreement.

## 10. Your controls and rights

In Settings you can:

- Choose local-only storage or iCloud sync, and change it any time.
- Turn encrypted sealed backup on or off per category, including "Sealed backup for your photos"
  (Section 5).
- Lock your photos' encryption key to this device *without* any backup, if you prefer the
  protection to the recovery (clearly warned; permanent).
- Choose whether Fernlet's local data files are included in your device backup ("Include local
  data in iOS backup" — excluded by default for new installs; see Section 2).
- Set an optional **duress PIN**: a second app passcode with one response you choose — open a
  **decoy** view with sensitive content hidden (nothing is destroyed), perform a **silent wipe**,
  or trigger a **recovery lock** (both described in Section 12). Entering it looks exactly like a
  normal unlock — nothing on the screen, in the unlock's timing, or in the app's activity log
  gives away that a duress PIN is configured.
- **Reset app lock** — permanently destroys every key that can open the sealed categories on this
  device (a crypto-erase): the sealed data on this phone becomes unreadable for good. A cloud copy
  in the opt-in encrypted sealed backup (Section 4), if you enabled it, is separate and survives a
  lock reset — turn that backup off to delete it.
- **Export your data** as a file you can save or share. The export is reached from behind a fresh
  biometric check, and it is *your* data, so it **includes your journal entries**. It leaves out
  period and cycle data, intimate-activity data, sensitive (Tier-2) memories, Worry Box notes,
  photo image data, and your private cryptographic keys. The file states its own contents in a
  preamble, so you can see exactly what you are about to share before you share it.
- Delete your iCloud copy.
- Delete your data.
- Manage or wipe the memories Fernlet keeps.

Depending on where you live, you may have additional rights (such as access, correction, deletion,
or portability). Because we do not hold your data on our own servers, you exercise these rights
directly in the app; contact us at fernletapp@gmail.com with any questions.

## 11. Children

Fernlet is not directed to children under 13. Intimate-tracking features are available only to
users who indicate they are 16 or older, and stay hidden and unavailable to everyone else. For those
users they are on by default — nothing is recorded unless you log it — and right after the age check,
onboarding offers to turn them off; Settings → Period & sensitive content can hide them at any time.
Hiding never deletes anything you have logged.

## 12. Data retention

Data is retained on your device until you delete it or delete the app. iCloud copies are retained in
your iCloud account until you delete them in the app or in your Apple ID storage settings. We hold no
copy we can read.

Things you put in a household are kept on its members' devices and, sealed, in their iCloud. After you leave, or use Delete Everything, they stay with the household with your name on them, and are the others' to keep or delete. Delete Everything tells you this before it starts.

Maps you download stay on your iPhone until you delete them or use **Delete Everything**. Cloudflare handles the requests under its own privacy policy.

A recipe or workout you send in Messages stays in that conversation — on your phone, on the
recipients' phones, and wherever it is forwarded — under Apple's retention, not ours; Fernlet cannot
delete it. The copy Fernlet keeps while a card you received waits for your review is deleted after
seven days, or by **Delete Everything**, which also empties the list the iMessage app shows.

One thing does sit outside your own iCloud storage, and only if you turned it on: **away hearts**
(Section 6). A heart you send while your friend is elsewhere is stored, sealed, in a shared area of
our iCloud database until their phone picks it up or your phone cleans it up. It is unreadable to us
and carries no name. Only the device that wrote a heart can delete it — so if you delete Fernlet
without first using **Delete Everything**, or turn the setting off, the hearts you already sent stay
there, because the information needed to delete them lived only on your phone. They remain sealed,
unreadable ciphertext that is never linked to you by name. Use Delete Everything, or turn away hearts
off, before you uninstall, and Fernlet clears them for you.

If you configured a duress PIN (Section 10), its responses have specific retention consequences:

- **Decoy** destroys nothing. It opens a view with sensitive content hidden; all your data is
  retained.
- **Silent wipe** immediately destroys every key that can open sealed data on this device — an
  instant, irreversible **crypto-erasure** — and then deletes the remaining local data, your iCloud
  copies, and the samples Fernlet wrote to Apple Health, on a best-effort basis. Encrypted backup
  data or in-transit "hearts" stored off the device may persist, but they are unopenable ciphertext.
  They are removed when the purge completes; if the purge cannot run — no network at that moment, or
  the app was already deleted — they stay where they are, sealed and unreadable, and nothing can
  address them afterwards to remove them.
- **Recovery lock** is **not** deletion. It destroys this device's unlock keys, so everything
  sealed stays on the phone as unreadable ciphertext — a lock-out, not an erase. The data can be
  recovered only in person, through a mutual QR ceremony with a second device **you** previously
  enrolled as your own recovery device. There is no cloud or remote route, and the recovery device
  is always your own — never us, never a third party.

## 13. Changes to this policy — and the promises that cannot change

If we make material changes, we will update the effective date above and surface the change in the
app.

Some of this policy is **permanent**. The following commitments are perpetual: they bind this
version of Fernlet, every future version, and any future owner or maintainer of the app:

- **Data you logged under this policy is never retroactively repurposed.** Anything Fernlet stored
  while this policy was in force stays governed by the promises that were in force when you logged
  it. No future update may reach back and use, upload, analyze, sell, or share that data under
  weaker terms.
- **The no-collection guarantee does not expire.** Fernlet is built so that the developer receives
  none of your health, journal, photo, memory, cycle, friend, or location data (Sections 1 and 8),
  and that guarantee binds every future version and owner — no future version may begin collecting
  from data you already entered.
- **Weakening ever requires your fresh, affirmative consent.** Any future change that would send
  existing data somewhere new, or handle it less protectively, takes effect only for users who
  explicitly and separately agree to it after being clearly told what changes. Continued use,
  silence, or installing an update is **never** consent to such a change — and declining must
  either leave the app usable with your data handled under the old terms, or let you export and
  delete your data first.

For everything else — clarifications, new features, stronger protections — continued use after an
update means you accept the revised policy.

How these promises are backed technically (build-enforced boundaries, a published network-egress
inventory, and a standing invitation to audit the app's traffic) is described in the project's
verifiability statement, `Docs/Verifiability.md`, alongside the source code.

## 14. Contact

Questions about this policy or your privacy: **fernletapp@gmail.com**
Michael Bowman Olay

---

*Fernlet is a wellness and self-care companion, not a medical device. It does not provide medical
advice, diagnosis, or treatment. If you are in crisis, contact your local emergency services or, in
the US, call or text 988 (the Suicide & Crisis Lifeline).*
