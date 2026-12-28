# Check-ins, copies and a new receiving key

What goes between a trainee and their coach that is more than a plan, and how each of it is locked, signed and bounded.

## A check-in

A ``CheckIn`` is what the trainee switched on, field by field. Every part can be missing, and a missing one means "not sent" and nothing else. The phone can't make one with a part in it that isn't switched on, and
the coach's device doesn't read one.

It always goes as a ``CheckInFile``, handed over in person in pieces (<doc:HandOverFormat>) or as an attachment. There is one format for both.

| Bytes | What | Who can read it |
| --- | --- | --- |
| 4 | `46 43 4B 49` | Everyone |
| 2 | The version, 1 | Everyone |
| 32 | The SHA-256 of everything after it | Everyone |
| 1,120 | The lock's own key | Everyone |
| The rest | The locked part. The whole file has a multiple of 256 KB | Whoever has the coach's receiving key |

The lock is HPKE with X-Wing, SHA-256 and AES-GCM-256, with `fernlet-coach|check-in|lock` for what it is for, and it covers the first six bytes. Inside are the phone's key for this coach (32), a signature by it (64), the check-in's id (16), the length of
the document (4), the document, how many photos follow (1), and zeros up to the end.

**The signature** is over the id, the hash of the receiving key it was made for, the document and the photos. So a coach can't pass a check-in on to another coach as if it had been sent to them. The key beside it says who signed, and only the
coach's list of paired phones says whose that is.

**Opening one** tells these apart, in this order: not a check-in, one of a newer version, damaged, whole with no receiving key on this device yet, whole and for another key, not genuine, and unreadable. "Not genuine" is also said of an inside that isn't laid out as one. A file that says it has photos says "needs an update" before its signature is looked at. A device that has no key yet keeps the file and tries again later.

**The same one twice.** A check-in that is sent again has the same id. The coach's app keeps one for each pair of ``CheckInFile/Opened/sender`` and ``CheckInFile/Opened/id``. An old file sent again by somebody who kept it is found by that too.

**Bounds.** A document has at most 512 KB, and ``CheckInLimits`` holds the rest: a food log has at most 14 days and 200 entries. A file has at most 32 MB, looked at before anything else. Photos have their place in the format, and one that has any says "needs an update" today.

## A copy

A ``CopyDocument`` is what the trainee gets to keep: clips with what was drawn on them, measurements, and for each exercise what to work on. It is JSON, handed over in person as an item, and it is in no link.

There is no place in it for another note of the coach's. Beside an exercise's name and `workOn` every text in it is an id, a day or one of a few fixed words, and `CoachCopyTests` holds the list. A clip in it has the id of the file that comes after it.

## A new receiving key

A trainee who comes by hears of it by itself, from the coach's standing. For one who doesn't the coach sends a ``NewKeyNotice`` as a link, `https://fernlet.com/coach-key/#v1.…`:

| Bytes | What |
| --- | --- |
| 2 | `46 4B` |
| 2 | The version, 1 |
| 16 | The coach's id |
| 4 | The edition |
| 1,216 | The new key |
| 64 | A signature by the coach's lasting key over the three before it |

The phone takes it only if it is signed by the key it knows this coach by, names that coach's id, and has an edition no lower than what is there. Then the trainee types the ``KeyNumber``: six digits that the coach tells them. It is one number for
everyone, worked out from the coach's signing key, their id and the new key. Taking a device off raises the edition and leaves the number as it is.
A notice of the key that is there already, with a higher edition, is saved without a number.

What comes of it is an ``AcceptedKey``, kept beside the standing and never in it. A notice doesn't say which devices were taken off, so the next hand-over still has to tell that. The one with the higher edition counts, and at the same edition the notice, because the trainee heard its number.
It remembers the signing key that vouched for it, so it is worth nothing once the coach was paired again with a new one.

## A signed link

``LinkSignature`` is what a coach's lasting key makes over the document of a text link. `FernletCoachLink` says what is in there and what a phone makes of it.

## What this doesn't prove

- **That what a trainee sends is true**, or complete.
- **When a check-in was made.** The date in it is the phone's.
- **That a new key is the coach's own wish.** Whoever has the coach's signing key can sign a notice, and in about a million tries find a key with a number they want. The number makes sure that the coach and the trainee have spoken, and no more.
- **That a coach never says a trainee's things on.** A signature can't stop a coach from showing what they got.
