# Release notes

What each release must tell the people who use Fernlet. [Release-Process.md](Release-Process.md) §4
requires the notes to call out any change to the egress allowlist, the privacy policy, key custody or an
at-rest format: those are the changes users are being asked to trust. A change of that kind adds its
lines here, under "Next release", in the same pull request that makes it. At release, the section is
copied into the GitHub Release and a new one is started.

This file was started on 2026-12-01. Fernlet has no tagged app release yet (the GitHub releases so far
carry build data only), so the first section counts from the last build testers installed: TestFlight
build 460, commit `0e8037ff` (PR #129, merged 2026-11-02). The changes of those four kinds between that
build and 2026-12-01 were gathered on 2026-12-01 from the change notes at the top of
[Privacy-Policy.md](Privacy-Policy.md), [No-Tracking-Wall.md](No-Tracking-Wall.md),
[PrivacyWipeCoverage.md](PrivacyWipeCoverage.md), [CloudKit-Schema-Deploy.md](CloudKit-Schema-Deploy.md)
and the code (PRs #130 to #255). PRs #256 to #289 were checked against the code on 2026-12-02 and their
missing entries added.

## Next release (not yet tagged)

### Changes you are being asked to trust

The privacy policy changed several times since build 460. Its effective date moved from October 31, 2026
through November 9, 10, 15, 19, 20, 21, 29 and 30 and December 1 to December 2, 2026. Each change is
listed below.

**Fernlet is on Apple Watch.**
- *What it does.* Follow today's workout from your wrist, see your map, log water or how today feels, breathe slowly, and put
  Sprout, Water, Next workout or Breathe on a watch face. It needs watchOS 27 and Fernlet on your iPhone.
- *Between your devices.* Your iPhone and your watch talk directly to each other. Your iPhone sends today's workout, the part of
  your map near you, and a short list for the watch face and the Today page (your companion's name, look and state, water, rest day,
  bedtime and wake-up time). The watch sends back what you did there. A route is deleted from the watch once your iPhone has it.
- *Apple Health.* The watch asks to run a workout and to read your heart rate. Only your iPhone saves the workout.
- *Heart rate.* "Heart rate during workouts" now covers lifting too, and keeps your highest steady heart rate and which workouts ran
  high, on your iPhone only. If you already used it, Fernlet asks you once before keeping anything.
- *Location.* The watch asks for its own location permission, for the map and for a run, walk or ride you start there.
- *Network.* The watch loads Apple's map for the area on its screen. No new address.
- *Privacy policy.* A new "On Apple Watch" paragraph ends §2, and §3 and §6 say the rest. The effective date is December 23, 2026.

**The Journal's day review is plain text now, not AI.**
- *On your iPhone.* A day reads as short plain sentences ("You logged 3 meals and did a workout. You slept
  well."), worked out when you open it and never stored. The summaries the AI wrote before are deleted from
  your iPhone.
- *Privacy policy.* §7's examples of AI features no longer include "summarizing your day". The effective
  date is December 12, 2026.

**Log meal puts the meals you usually log at a place first.**
- *Kept on your iPhone.* When you log a meal for today at a place Fernlet already knows (a home, the
  hotel of a stay, a place you asked it to remember, a place you eat, a workout space), the meal's name
  is kept with that place: at most 30 names a place, with no time or day. It is sealed with your places
  and never synced, backed up, exported or given to the AI. A place to eat already kept this.
- *Location.* Log meal reads only a reading the map already took: precise and no older than 15
  minutes. Logging a meal never starts location or asks for it. With location off, nothing is kept.
- *After a workout.* For two hours after a workout, meals you logged after earlier workouts come
  first. This reads the food and workout logs and keeps nothing new.
- *Switches.* Each kind of place follows its own Home map switch. Nothing is kept or shown in a decoy.
- *Your usuals.* When you take a meal off Log meal's row of usual meals, its name is kept in a list on
  this iPhone (at most 200 names, never synced) so it stays off. Delete everything removes the list.
- *Privacy policy.* §6's "Where you've been" paragraph gains three sentences on this. The policy's
  effective date is now December 2, 2026.

**Fernlet reads how hard a workout was rated in Apple Health.**

- *What changed.* A workout another app saved to Apple Health used to arrive as "moderate" every time.
  Fernlet now reads the workout's effort rating (yours, or Apple Watch's estimate) and gives it a level
  of light, moderate or hard. Without a rating, a cardio-type workout's level can come from its average
  METs or its active energy.
- *Apple Health.* Two new types Fernlet asks to read, with the workouts it already asks for: workout
  effort and estimated workout effort. Both are read only. Nothing new is written to Apple Health.
- *At-rest format.* The rating is not kept. An imported workout, which stays in the device-only Health
  file and never syncs, gains one optional field naming the kind of reading its level came from.
- *Privacy policy.* §3's list of what Fernlet reads adds the effort rating of a workout. Effective date
  unchanged (December 1, 2026).

**Settings no longer reset after Fernlet wakes on a locked iPhone.**

- *What changed.* If iOS woke Fernlet while the iPhone was locked, its settings could go back to their
  defaults. Fernlet's settings file can now be read once the iPhone has been unlocked after a restart,
  and Fernlet puts back settings a launch could not read.
- *At-rest format.* The app's default file protection (the `default-data-protection` entitlement) goes
  from "complete" to "until first unlock". It decides the protection of a file that sets none of its
  own, such as the settings file. Four writes that relied on the old default now set "complete"
  themselves: the two upload files for encrypted backups, the cycle notes waiting for Private to open,
  and the record of items already imported.
- *At-rest format.* New file `Application Support/SettingsBackup/settings-backup.plist`: a copy of
  Fernlet's whole settings file, refreshed when Fernlet goes to the background. It is protected until
  first unlock, outside device backups, and never synced. Delete everything replaces it with a copy of
  the cleared settings.

**iCloud syncing pauses when this iPhone changes to another iCloud account.**

- *What changed.* When the iPhone signs in to a different iCloud account, Fernlet pauses iCloud sync and
  the encrypted backup, and holds photo backup uploads, until you choose. It deletes nothing in either
  account.
- *Kept on your iPhone.* A tag for the iCloud account: the first 16 bytes of a SHA-256 hash of the
  account token iOS gives Fernlet. It can't be turned back into your Apple ID. It is kept beside iCloud
  sync, the photo backup and the encrypted backup, with one more bit while photo uploads are held, and is
  never synced.
- *Delete everything.* Removes the tags and the bit, with one exception: iCloud sync's tag stays if the
  iPhone is signed in to another iCloud account, or to none, so that syncing stays paused until you
  choose. While photo uploads are held, Delete everything deletes no photo backup in either account.

**Places you keep stand on the map as little buildings.**

- *What changed.* Your favourite places to eat, the restaurants and gyms you remember, and your workout
  spaces stand as small buildings. You can choose a place's building and colours, and stand a workout
  space at a gym.
- *Egress allowlist.* No new host. While Home's map is open, Fernlet asks Apple Maps about each favourite
  place to eat and remembered restaurant or gym that has no building yet, including one you renamed. It
  sends Apple's own reference to the place, not a location, and stops asking once the building is known.
- *At-rest format.* `places-device.bin` and `places-marks.bin` keep Fernlet's own word for the building
  (such as `cafe` or `gym`), taken from Apple's category, which is read and dropped. Apple's name and
  category are never stored. `places-device.bin` also keeps, for a gym or workout space, the ids of up
  to 30 workouts logged there and the building each points to (no time or day), and the building and
  colours you pick. All of it is sealed with your places and never synced.
- *Privacy policy.* §6's Apple Maps sentence now says Fernlet keeps its own word for the building, and a
  new sentence says a workout logged at a remembered gym or a workout space is kept with that place. Both
  describe what Fernlet already kept. Effective date unchanged (December 2, 2026).

**The Wardrobe remembers when a piece was last put on.**

- *What changed.* The Wardrobe can sort by "Worn lately".
- *At-rest format.* Fernlet's settings gain a date for each piece you put on, under the piece's id or a
  starter piece's name. With iCloud sync on, it goes with the rest of your settings to your own iCloud.
  It is never sent to friends. Deleting a piece you made removes its date.

**Logged days, workouts and scores gained small fields.**

- *At-rest format.* Four optional fields, which go to your own iCloud with the rest when sync is on: a
  logged food's plain group (such as `vegetables`), whether a workout was picked off your plan, whether
  you have saved your body details, and which version of the scoring made a day's score. A day's stored
  parts also keep what the earlier sleep, food and exercise scoring would have given. Older builds ignore
  them.

**Fernlet now reads a post you share from Instagram or TikTok.**

- *What changed.* When you share a post from Instagram or TikTok to Fernlet and the share does not
  already include the recipe, Fernlet asks that site for the post, once, while you look at the review,
  and reads its caption. If the recipe is not there, it may read a link in the caption to the creator's
  own website, fetch the post's pictures (read on your phone, then discarded), or, for a TikTok video,
  fetch the text of what is said in it. When a TikTok caption lists the ingredients and gives no steps,
  Fernlet fetches that text too and takes the steps from it. A post you share from Safari is read the
  same way as one shared from the Instagram or TikTok app. Until now Fernlet never contacted either site.
- *Steps from what is said.* Those steps leave out the talk between the cooking (a sentence stays only
  when it names a cooking action, an amount, a time or a heat). When the on-device helper can run, it
  rewrites each kept sentence as a short step, on your iPhone, one sentence at a time; Fernlet uses a
  rewrite only when every word of it was said and no amount, time or heat was lost or changed. The
  review shows what was actually said under "What was said". That text is not saved with the recipe.
  The recipe is named after its dish from the caption's own tags. No new host, and no new request.
- *Names and written steps from a caption.* A recipe from an Instagram or TikTok caption is named by
  the title the caption opens with, when it has one, before a tag or the helper's own name is
  considered; a name the helper gives is used only when every word of it is in the caption. Steps a
  caption writes with dashes for bullets are read as one step each, and a "Method" heading followed
  by an emoji is read as a heading. Written steps are otherwise left as the writer wrote them. A
  recipe read in parts now says why the helper did not read it, as a single recipe does.
- *The helper no longer writes steps a caption does not have.* For a caption that lists only
  ingredients, the on-device helper could write a whole method with times and heats nobody stated.
  Steps it gives are now checked against the text and dropped when they were not read from it.
- *Egress allowlist.* One host is added to the list of hosts Fernlet itself chooses to contact:
  `www.instagram.com`, for a shared photo post's embed page, which names the post's pictures. The
  shared post's own address is yours and is asked for as you shared it, with everything after the `?`
  removed. `RecipePostClient.swift` joins the files allowed to make a request, and it is the only one
  that asks Instagram or TikTok for anything. See [No-Tracking-Wall.md](No-Tracking-Wall.md) §3 and §4b.
- *What the site sees.* Your internet address and which public post was asked for, as it would if you
  opened the link in a browser. No cookies, no login, no referrer, nothing that identifies you, and
  nothing in the background. The requests carry a Safari client name (the iPhone's; the Mac's for a
  TikTok video's page, which is the one that keeps the caption's lines), so they do not say they come
  from Fernlet.
- *Limits.* At most 40 posts a day from each site. If a site refuses a request, Fernlet shows "paste the
  caption or pick a screenshot", does not try again, and asks that site for nothing for an hour.
  Comments are never read and the video is never fetched.
- *The sites' terms.* Instagram's terms of use (4.2) and TikTok's (3.4) forbid collecting from them by
  automated means. Fernlet reads only a post you share, one at a time, and this is stated plainly in
  [No-Tracking-Wall.md](No-Tracking-Wall.md) §6.
- *Privacy policy.* Section 7 gains the paragraph "Reading a post you share from Instagram or TikTok".
  The policy's effective date is now December 1, 2026.
- *Kept on your iPhone.* A count of posts asked for today from each site, and when a pause after a
  refusal ends. Nothing about which posts. "Delete everything" removes it.

**A recipe in another language can be translated on your iPhone.**
- *What leaves your iPhone.* Not the recipe. Apple's own translation works on the iPhone; Apple may
  collect that Fernlet asked and which two languages, never the text. No new site is contacted, and no
  language is downloaded.
- *When.* Only while the AI helper is on, on iOS 26.4 or later with Apple Intelligence, for recipes from
  posts, web pages, pictures and pasted text. A recipe a friend sends is never translated.
- *The amounts.* Fernlet reads them from the recipe's own lines (in Italian, French, German, Portuguese
  and Spanish), and quotes each line as written under its row. "Original words" shows the recipe as it
  was, and "Keep the original" puts the name and steps back.
- *Without it.* Fernlet asks you to paste the translated caption, or reads the recipe as it is.
- *Privacy policy.* §7 gains three sentences on this. Effective date unchanged (December 2, 2026).

**Live planes nearby: a new site Fernlet can contact, off by default.**

- *What changed.* With **Live planes nearby** turned on (Settings → Home map; off by default), Home's
  map shows the planes flying near the area on screen. Fernlet asks adsb.lol, a community flight
  tracker, for them.
- *Egress allowlist.* Adds `api.adsb.lol`: one request at most every 30 seconds and at most 400 a
  day, only while Home's map is on screen, never in the background. It sends the centre of a fixed
  grid square about 55 km across (never your own position), plus your internet address. A failed
  request waits longer before the next try. Also adds `www.adsb.lol`, the credit link. Fernlet never
  fetches that page; tapping the link opens it in Safari.
- *Kept on your iPhone.* Only today's count of requests. Nothing about the planes.
- *Privacy policy.* §6 gains "Live planes nearby (off by default)". Effective date November 19, 2026.

**The passport keeps a flight's aircraft type and tail number from a Flighty file.**

- *What changed.* When you import flights from a Flighty export, the passport now also keeps each
  flight's aircraft type and tail number, which it used to drop.
- *At-rest format.* Flights in the passport gain two optional fields, and so does the passport's
  encrypted backup, if you turned that backup on. Older builds ignore them.
- *Privacy policy.* "Airports and flights" says these two fields are kept, encrypted in the passport
  on this iPhone. This was part of the November 19, 2026 change.

**When a drive ends, Fernlet asks Apple Maps what's nearby, so it can offer a check-in, a meal or a workout.**

- *What changed.* When a drive ends, the blue button can offer "Check in at …" at a hotel. Since
  November 27 it can also offer "Log a meal here" at a restaurant and "Start a workout here" at a gym.
  At a place you already keep, the offer comes from what Fernlet already knows about it.
- *Egress allowlist.* No new host. This is a new use of Apple Maps, which already draws the map:
  one request per drive end, sending that point, a 150 m radius and the kinds of place. Hotels and
  gyms are asked for only with "Remember places I stop at" on, restaurants only with "Remember places
  I eat out" on. This lookup may run in the background while background mapping traces the drive.
- *Kept on your iPhone.* The place's name and point are held in memory only. A hotel is kept only if
  you tap to check in, encrypted on this iPhone, like a hotel you mark yourself. A restaurant is kept
  only if you log a meal from its offer with "Remember places I eat out" on, like any place you eat
  out: Apple's reference to it and your own point, never its name.
- *Privacy policy.* §6 adds the drive-end sentence. It set the effective date to November 15, 2026,
  and was widened on November 27 without a new date.

**Tapping a subway ride asks Apple Maps for the stations at its two ends.**

- *What changed.* A ride with no GPS, such as a subway, is worked out afterwards from the gap in GPS
  and your iPhone's motion data. It is kept as a straight dotted line. Tapping that line shows the
  nearest stations.
- *Egress allowlist.* No new host. Only on your tap, two Apple Maps requests: each end's point, a
  400 m radius and the "public transport" kind. The names are shown and never kept.
- *At-rest format.* The ride is kept with your other rides as a trip of two points (see "Fernlet
  keeps your train, bus and ferry rides").
- *Privacy policy.* §6 adds both sentences. Effective date November 20, 2026.

**Sharing a recipe into Fernlet asks for the page less often.**

- *What changed.* A recipe page shared from Safari now opens in the recipe editor without being
  downloaded again: the share takes what Safari already loaded. A bare link shared from another app
  is fetched once, while you look at the review.
- *Egress allowlist.* No new host. Fewer requests than before: the old share path fetched every
  shared page a second time. A link's tracking parameters (`utm_…`, `fbclid`, `igsh` …) are removed
  before the link is kept in the recipe's notes.
- *At-rest format.* A share waits in a new inbox in the app group (at most 20 shares and their
  pictures, protected until first unlock) until Fernlet reads it. Fernlet deletes it once read.

**Two credit links Fernlet never fetches.**

- *What changed.* The map now draws real coasts, lakes and rivers from OpenStreetMap data that ships
  inside the app. The food catalog adds the Canadian Nutrient File, which also ships inside the app.
- *Egress allowlist.* Adds `www.openstreetmap.org` (the "© OpenStreetMap" credit) and
  `open.canada.ca` (the licence named under Acknowledgments). Both open in Safari only when you tap
  them. Fernlet sends them nothing and never downloads either dataset.

**A friend search no longer shows strangers your phone's long-term key.**

- *What changed.* Fernlet's nearby-friends component moved to ProximityKit 0.2.1 (0.2.0 brought what is
  described here; 0.2.1 only adds to it). Before a friend
  search sends your phone's long-term key, the other phone must first prove it is a friend you kept
  or the person you just tapped. The search's own names and identities change every 15 minutes
  instead of lasting until Fernlet closes. Nearby phones see your name before you share a recipe only
  if they are friends you added. Turn on **Show my name to everyone** (Nearby friends, off by
  default) to show it to everyone.
- *Key custody.* No new stored key. Each pair of friends derives two new keys from keys they already
  hold. One lets the phones recognize each other before a search goes further. The other makes the
  rotating codes that name you to friends when you share a recipe. The search's TLS identity is
  replaced every 15 minutes.
- *What remains.* A nearby phone can still tell that a Fernlet is searching, and that it is the same
  one within one 15-minute window.
- *Compatibility.* Phones on the older ProximityKit 0.1.x and phones on 0.2.0 or 0.2.1 do not meet in
  hangouts. Update both phones. Phones on 0.2.0 and 0.2.1 do meet.
- *Privacy policy.* §6 adds "Sharing a recipe in person".

**Recovery code for your encrypted backups.**

- *What changed.* In Privacy & data you can make a 12-word recovery code. If you lose iCloud
  Keychain, the code reopens your encrypted backups. It opens backups only, never your Fernlet
  passcode. "Check my code" tells you whether a code still works.
- *Key custody.* The code is shown once and never stored. Your iPhone keeps only the code's public
  half. Each backup key is sealed to that public half (HPKE, X25519, ChaCha20-Poly1305), and the
  sealed copies go in your own iCloud private database. A key recovered with the code is saved on
  this iPhone only, never synced. A new code stops the old one working only after you type three of
  its words back. Lose both the code and iCloud Keychain, and no one can open the backups, not even
  Fernlet.
- *At-rest format.* New iCloud record type `RecoveryEscrowRecord`. Delete everything removes it.
- *Privacy policy.* §4's paragraph on the encrypted backup now describes the recovery code.

**Each phone keeps its own copy of a day in iCloud, and deletions stay deleted.**

- *What changed.* With iCloud sync on and two devices (for example an iPhone and an iPad), each device
  now writes its own copy of a day, and Fernlet merges them meal by meal. Something deleted on one
  device no longer comes back from the other. This also covers clothing designs and saved recipes.
- *At-rest format.* Day records in iCloud gain a random per-install device id (`deviceKey`, not a
  hardware id). Each entry gains a timestamp, and the record gains a list of deleted entry ids (an id
  and a date each, nothing of the entry). A deleted design or saved recipe keeps only its id and the
  date it was deleted. Every synced record now carries a format number. Update every device before
  syncing: an older build can undo the merge.

**Memories get their own iCloud records, and a memory can be kept private.**

- *What changed.* Core memories move out of the main synced record into one iCloud record each, and
  a deleted memory stays deleted on your other devices. "Keep private" moves a memory into the sealed
  Private store. It is then never synced as a memory, never shown on Home and never used by the AI.
- *At-rest format.* New iCloud record type `CD_MemoryRecord`, filled on first launch after the update.
  On this iPhone, a new sealed `PrivateMemory` table holds one encrypted entry per private memory.
  The journal's encrypted backup carries those private memories as a new section.
- *Key custody.* No new key. Private memories are sealed under the Private tab's existing content key.

**Fernlet keeps the train, bus and ferry rides it traces.**

- *What changed.* With background mapping on, Fernlet tells a train or ferry ride from a drive and
  keeps each ride (the day, its start and end, and the way it went) until you forget it or clear the
  map. A ride in progress is saved every few minutes so it isn't lost if Fernlet closes.
- *At-rest format.* New files in the map's encrypted folder on this iPhone: `worn-trips-<n>.bin`
  (the rides), `worn-trip-meta.bin`, `worn-trip-ride.bin` (the ride in progress) and
  `worn-trip-queue.bin` (rides waiting to be sorted after a locked start). A rail and ferry map ships
  inside the app and is never downloaded.
- *Privacy policy.* §6's motion sentence adds trains, buses and boats, and a new sentence says rides
  are kept. Published November 16, approved November 19, 2026.

**The map shows the roads and paths you use most.**

- *What changed.* With background mapping on, Fernlet counts how often you pass along each part of
  the map and when you last did, so your most-used roads and paths show, and fade when you stop
  using them.
- *At-rest format.* New encrypted files in the map's folder: `fog-ways.bin` and its locked-phone
  buffer `fog-pending-ways.bin`. They are deleted with the map.
- *Privacy policy.* §6 adds the sentence on counting passes, and the map widget's sentence adds the
  paths and roads you use most. Effective date unchanged (November 15, 2026).

**The map marks, more lightly, ground you only drove past.**

- *What changed.* Ground you drove or rode past now shows through a lighter fog until you walk it.
- *At-rest format.* New encrypted files in the map's folder: `fog-driven.bin` and
  `fog-pending-driven.bin` (cell ids only).
- *Privacy policy.* §6 now says so. The code shipped earlier and the policy caught up on November 19,
  2026.

**Road trips share the road and photos with the people on them.**

- *What changed.* A road trip you start or join shares its road and photos with the people on it,
  in person only. Each person gets only the stretch they were there for. The trip has its own
  disposable camera, with 30 photos per person.
- *At-rest format.* New encrypted files in the map's folder: `road-trips.bin`,
  `road-trip-line-<trip>-<n>.bin` and `road-trip-photo-places.bin`. A new sealed photo folder,
  `RoadTripPhotos/`, holds the pictures, thumbnails and `RoadTripPhotoIndex.sealed`.
- *Key custody.* No new key: trip photos use the camera's existing photo key, under their own
  purposes.
- *Privacy policy.* §6 adds the road trip sentence, and the Local Network permission text names "the
  road driven together". Effective date November 10, 2026.

**Background mapping reads Motion, and recognizes your car.**

- *What changed.* Turning on background mapping now also asks for Motion & Fitness. Fernlet uses it
  to tell a drive from a bike ride. When you leave a place, Fernlet asks iOS to tell it, then checks
  for a couple of minutes. Fernlet also notes which Bluetooth audio devices are connected during a
  drive, so it can recognize your car.
- *At-rest format.* For each such device, a scrambled tag, plus the names of the devices you mark as
  your cars. Since November 19 these and the per-install salt the tags are made with sit in one
  file, `WorldCars/car-book.json`, outside device backups. They used to sit in UserDefaults.
- *Key custody.* That salt is created once per install and never replaced.
- *Privacy policy.* §6 adds Motion and the Bluetooth sentence. Effective date November 9, 2026.

**Background mapping follows a walk, and checks when you close Fernlet on the move.**

- *What changed.* If the check after you leave a place finds you walking, Fernlet keeps following the
  walk so the map uncovers along it. It stops a few minutes after you stop. It also runs the same
  check when you close Fernlet while moving.
- *Kept on your iPhone.* Nothing new: the same map cells as before.
- *Privacy policy.* §6 adds both sentences and "walking" to the motion sentence. Background location
  is used for longer, behind the same off-by-default switch. Effective date November 20, then
  November 21, 2026.

**Tracker diary (off by default).**

- *What changed.* An optional switch in Settings → Home map keeps 48 hours of what background mapping
  did and when, with no places in it, to help explain the map.
- *At-rest format.* New encrypted file `tracker-diary.bin` in the map's folder: event names, times and
  counts only. It has no field for a location. It is removed when the switch goes off, and by every
  wipe.
- *Privacy policy.* §6 adds the tracker diary sentence (November 20, 2026).

**A walk is saved as it goes.**

- *What changed.* While a walk you started is under way, Fernlet keeps its line so far, so the walk
  isn't lost if Fernlet closes. That copy is deleted once the walk is logged. This happens whatever
  "Save new routes" says.
- *At-rest format.* New encrypted file `walk-checkpoint.bin` in the map's folder, written about once a
  minute.
- *Privacy policy.* §6 adds the sentence. Effective date November 30, 2026.

**Home's quiet-place card keeps a small summary outside Private.**

- *What changed.* Home can gently suggest a place you haven't visited in a while.
- *At-rest format.* New encrypted file `places-summary.bin`, never synced or backed up. For each place
  it keeps its kind or your own name for it, the day you were last there and a recent visit count.
  It holds no Apple name, point or reference, and is deleted with the map history.
- *Privacy policy.* §6's Places you return to adds the sentence, and the widget sentence names the
  exception. Effective date November 29, 2026.

**Sprout can mention the city you travelled to.**

- *What changed.* Sprout's memory notes that a day was a travel day, so the AI on your iPhone can
  mention it.
- *Kept on your iPhone.* A "travel day" memory in the device-only memory file. It names only the city
  and the day, never the airport, the times or where you were, and only while the AI runs on the iPhone.
- *Privacy policy.* "Airports and flights" adds the sentence (November 15, 2026). On December 1, 2026 it
  changed from "only the city" to "only the city and the day", which is what Fernlet already kept.

**Flights from Calendar count as yours only once you take them.**

- *What changed.* A flight found in your calendar counts as yours only once Fernlet sees you take it
  or you add it yourself. One that is only in the calendar stays planned and is dropped a couple of
  days after it leaves.
- *Privacy policy.* The calendar-flights sentence is corrected to match. Clarification only, dated
  November 19, 2026.

**The privacy policy names the records kept about time with friends.**

- *What changed.* No app behaviour changed.
- *Privacy policy.* §6 names each record kept about time with friends and where it lives. The heart
  ledger, friends' last-shared vibe and look, how often you meet, group activities, reports, hangout
  photos awaiting review and who was at the last hangout are on this device only, out of backups and
  erased by Delete everything. The friends list and its history, the connection log and designer
  names on clothes from friends are in the iCloud snapshot when sync is on. A correction: friends'
  shared photos ride the device backup and are kept by Delete everything, by design. Effective date
  unchanged (November 30, 2026).

**Today's workout plan is kept in a file for the day.**

- *What changed.* Today's committed guided plan survives iOS closing Fernlet.
- *At-rest format.* New file `Application Support/FernletTodaysPlan/todays-plan.json`: the day's
  sessions, what you typed under "Anything else?", and the limits and space the plan was built for.
  It is on this device only, outside backups, with complete file protection, holds one day only, and
  is removed by Delete everything.

**The "Your drive" widget gets its own file.**

- *What changed.* A small Home Screen widget, also shown in CarPlay, counts the new map tiles a drive
  uncovers.
- *At-rest format.* New file `FernletWidgets/WidgetDrive.json` in the app group: the tile count and
  two times only, with no place, line or cell.

**Saved recipes and recipe cards gained new fields.**

- *What changed.* Recipe parts become recipes of their own, moved once on first launch. A food or
  recipe line can now carry its alcohol, and recipe steps carry tags so alcohol cooks off by step.
- *At-rest format.* Saved recipes gain the parts link, alcohol and step tags. A recipe card sent in
  Messages is format 3 when the recipe has alcohol. Older builds can't read that card. Other cards are
  unchanged.

**A recipe or plan too long for a Messages card goes as a file.**

- *What changed.* In Messages, a recipe or plan too long for a card is attached as a
  `.fernletrecipe` or `.fernletplan` file.
- *At-rest format.* Two short-lived files: the one outgoing attachment, which the next one replaces,
  and a received file waiting for its review.

### Also in this release

- A recipe that is read without a name is asked for one before the editor opens.
- Pictures or text that hold several separate recipes (an Instagram carousel, a TikTok photo post, shared
  photos, picked screenshots, a caption, shared or pasted text, a web page) open a list of the recipes: tick the ones to keep,
  then check each in turn. Each read from pictures is offered its own photo, and at most five are listed. The pictures are read on your iPhone as before;
  nothing new is contacted or kept.
- A TikTok or Instagram link pasted into Import recipe is no longer fetched under Fernlet's own name; share
  the post to Fernlet instead.
