# Handing things over

How a paired coach's device and trainee's phone know each other again, and how plans, recipes, videos, check-ins and copies go from one to the other.

## Overview

The rules are ``HandOverCoach`` and ``HandOverPhone``. They run between two devices that saved each other's lasting key in a pairing
(<doc:PairingFormat>), straight after it on the same connection or at any later meeting. Fernlet runs the phone's side, switched off in every shipping build.

## The steps

| | Who | What is sent | What it proves |
| --- | --- | --- | --- |
| 1 | Coach | A new random number | Nothing |
| 2 | Phone | A new random number of its own | Nothing |
| 3 | Coach | A signature by the coach's lasting key over the mark, both numbers and that key | That this is a device with the coach's key, on this connection, now |
| 4 | Phone | Its lasting key for this coach, and a signature by it over the mark, both numbers and both keys | That this is the paired phone, on this connection, now, and that it means this coach |
| 5 | Coach | Which of the coach's devices this is, and how the coach stands: their id, the receiving key and the devices they took off | Nothing more. It counts because of steps 3 and 4 |
| 6 | Phone | The mark of what it has saved of that | That it said so |
| | Coach | What this coach calls the trainee, sent straight after step 5 | |
| | Phone | That it has saved that id | |
| 7 | Coach | One plan, recipe or copy | |
| 8 | Phone | What became of it. Then the next one goes | |
| | Both | Files in pieces, each way: a coach's videos and clips after the last item, a check-in from the phone at any time after step 6 | |
| 9 | Coach | "Nothing more for now", and at the end "done" | |
| 10 | Phone | "Done" | |

**The coach goes first.** Someone who poses as a coach learns a random number and nothing about the phone. Someone who calls the coach's
device learns a signature. With the coach's public key they can tell by it that this is that coach, and the coach's name is in the list anyway. They don't learn
the coach's id, which device it is, or that anything waits to be handed over.

**Why both numbers.** The mark is `ProximityHostedPair.binding`, used as it is. It belongs to the pair and stays the same when two devices lose each other and connect again. The numbers are new each time, so nothing signed before a drop holds after it.

**From step 5 on nothing is signed.** The connection is encrypted between two ends that have just proved who they are, and the transport keeps messages whole and in order.
All of it rests on the mark being that pair's.

## How the coach stands

``CoachStanding`` holds the coach's id, an edition number, the receiving key and the devices the coach took off, at most 64. The coach's device says it at every hand-over, before
anything else, so a new receiving key or a removed device reaches the phone in person by itself.

- The phone saves it only if its edition is higher than the one it has or is saving just then. One of the coach's devices that hasn't heard of the new key yet can't bring the old one back, and hands things over all the same.
- The edition goes up by one when the receiving key is made or replaced and when a device is taken off, and for nothing else.
- Two devices may each make the same edition. Then the one with the larger mark counts, so every phone ends up with the same one. The coach's device that finds out makes one more, higher than both, with the
  newest key and every device that was taken off.
- A device that is on the list, the phone's or the new one, is refused.
- The first hand-over is where the phone learns the id. The coach only says it: nothing proves whose it is. Fernlet gives the rules the ids of all its other coaches, and
  an id that belongs to one of them is never just taken. Once a coach's id is known, any other id under this key is refused.

## What the coach calls the trainee

A UUID that the coach's app makes for each trainee, always the same for one trainee and never a name. It isn't part of the standing, because it is another one for each phone and an edition belongs to
all of them. The phone saves it beside the standing (``HandOverPhoneAction/keepAddress(_:)``) and says so. Then a text link with that id is known there as its own.

It is said at every hand-over until it is saved. So a phone that was paired by an earlier version has it after its next hand-over, without pairing again. Until then it can tell that an addressed link is from
its coach, and not whether it is for this trainee. While the trainee is asked about a coach with a new key, the id waits for their yes like everything else.

## A coach with a new key

A coach who made a new key and was paired again has the same id as before. That looks just like somebody taking the id, so the trainee has to say that it is the same coach. It can only come up at the first
hand-over after a pairing, in place of step 6:

| | Who | What is sent | Then |
| --- | --- | --- | --- |
| 6a | Phone | "I'm asking the trainee" | Neither side counts the time. One item may have come already: the phone holds it, unread |
| 6b | Phone | After yes, once the new key and this standing are saved in the place of the old ones: step 6 as always | The 60 seconds for the item start now |
| 6c | Phone | After no, a closed question, a lock, "done" from the coach's device, or a save that failed: it stops, with "not kept" | Nothing of the pairing is left on the phone, and the earlier one is as it was. Only where the phone couldn't take the pairing out before it asked, it says "not kept" at once and still knows the new key, without an id |

- A lost connection while the question is open is a no as well, and nobody can tell the coach's device so. If the same phone proves who it is again, the trainee had said yes just before.
- The new key is a new beginning. After yes the standing that the coach's device says now counts, also when its edition is lower than the one saved under the old key.
- What the trainee is asked rests on nothing but the id. Whoever was paired in person and knows a coach's id can raise the question, and the trainee's yes is the only thing that puts them in that coach's place.

## What is handed over

**A plan or a recipe** is the document inside a text link, as `CoachLinkDocuments` in `FernletCoachLink` writes and reads it: the same JSON, without the address and the compression, up to 240 KB. This module
doesn't look inside. Fernlet reads it only now, and refuses one whose own id, kind or coach isn't what the hand-over said. The coach is named by id; a name in it is only shown.

**A copy** is a ``CopyDocument``: see <doc:CheckInFormat>. Its clips come after it as files.

The phone answers every item:

| | |
| --- | --- |
| Saved, left out, already had it | |
| Waiting | The trainee has to decide. Another answer follows, now or at the next meeting |
| Receiving is off | The trainee switched off plans and recipes from this coach |
| No room, couldn't save | |
| Needs an update | It was made for a newer Fernlet |
| Can't be read | Damaged, or not from this coach |

After a lost connection both start again at step 1, and everything without a final answer goes again. The phone may have saved it already, when only its answer was lost. It knows the item by its id
and says that it had it.

"Finish" doesn't wait for what is still under way. What has no final answer stays in ``HandOverCoach/unanswered`` and ``HandOverCoach/unansweredFiles``, for the next meeting.

## Files in pieces

A coach's video, a clip or a check-in is too large for one message. It goes in pieces of 192 KB as messages like all others, over the same connection, and one at a time in each direction.

| | Who | What |
| --- | --- | --- |
| 1 | The device that has it | Offers it: its id, its kind, its size and the SHA-256 of all of it |
| 2 | The other | "I have so much of it", which is nothing for a new one. Or an answer that ends it: has it already, doesn't want it, has no room |
| 3 | The device that has it | The pieces from there on, in order. At most four are on their way or not yet saved |
| 4 | The other | "Saved up to here", after each |
| 5 | The other | Once it has all of it and the hash is right: what became of it |

- **It carries on where it stopped**, after a lost connection, after either app was closed, and at a later meeting. The file is known by all of its offer, so one with the same id and another hash starts from nothing.
- **A piece has one place.** It has to start where the last one ended and be as long as it has to be there. Anything else is out of turn and ends the hand-over, before the app hears of it.
- **The size and the hash of an offer are only claims.** The size is held to the most its kind may have before anything is asked for, nothing is written beyond it, and the app gets the file to open only once the hash of what is
  on its disk is right. If it isn't, everything of it is thrown away and it comes once more from the start. A second time it is given up as damaged.
- **Only the other device's silence counts**, 60 seconds of it. A device whose own app is still reading or writing doesn't give up on the other.
- Either side can end one file and go on with the next: the one that has it takes it back, the other says no.
- A coach's device sends videos and clips and a phone only check-ins. An offer of another kind isn't read.

The largest file is 64 MB for a coach's video, which is twice what 60 seconds have at 4 Mbit/s, 96 MB for a clip, twice what 30 seconds have at 12 Mbit/s, and 32 MB for a check-in. One hand-over sends at most 100 files each way and makes at most 1,000 offers over one connection. What is more comes straight back to the app.

ProximityKit's session has files of its own. They go on by themselves after a drop, and are thrown away when the app or the session ends, and they are read from and written to a file that anyone with the disk can read. Neither fits: a video
should go on at the next meeting, and the coach's app keeps clips of a trainee locked. So its limit for files stays zero.

A file is answered as an item is, with four more: damaged, and from the coach's device about a check-in: no key here yet, none of the keys opens it, and not from the phone that brought it. "No key yet" is said to the offer, so nothing
of the check-in goes over. A file that was damaged, had no room, couldn't be saved or met no key can be given again in the same meeting. Any other answer is the last.

## The bytes

The frame is the one in <doc:PairingFormat>, with `48` for the protocol. An id is 16 bytes, a mark and a device 32.

| Kind | From | What | The rest |
| --- | --- | --- | --- |
| `81` | Coach | Greets | The number |
| `82` | Coach | Proves | A signature |
| `83` | Coach | How the coach stands | The device, the coach's id, the edition (4), 0 or 1 (1) and with 1 the receiving key, how many devices were taken off (1), and each, in order |
| `84` | Coach | An item | Its id, `50` plan, `52` recipe or `43` copy, the document |
| `85` | Coach | Nothing more for now | |
| `86` | Coach | What it calls the trainee | The id |
| `8E` | Coach | Done | |
| `8F` | Coach | Stops | Why (1) |
| `01` | Phone | Answers | The number |
| `02` | Phone | Proves | The key, a signature |
| `03` | Phone | What it has saved | The mark of the standing |
| `04` | Phone | What became of an item | Its id, the answer (1) |
| `05` | Phone | It is asking the trainee | |
| `06` | Phone | It has saved what the coach calls the trainee | The id |
| `0E` | Phone | Done | |
| `0F` | Phone | Stops | Why (1) |

Files have the same words both ways. The first number is the phone's and the second the coach's device's:

| Kind | What | The rest |
| --- | --- | --- |
| `10` `90` | Offers a file | Its id, `56` coach's video, `43` clip or `49` check-in, the size (4), the SHA-256 |
| `11` `91` | A piece | The file's id, where the piece starts (4), its bytes |
| `12` `92` | Takes a file back | Its id |
| `18` `98` | Wants the rest | The file's id, how much it has (4) |
| `19` `99` | Has saved | The file's id, up to where (4) |
| `1A` `9A` | What became of it | The file's id, the answer (1) |

Answers about a file: 1 saved, 2 already had it, 3 not wanted, 4 receiving is off, 5 no room, 6 couldn't save, 7 damaged, 8 can't be opened, 9 needs an update, 10 not genuine, 11 no key yet.

Answers about an item: 1 saved, 2 waiting, 3 left out, 4 already had it, 5 receiving is off, 6 no room, 7 couldn't save, 8 needs an update, 9 can't be read.

Why it stops: 1 cancelled, 2 not genuine, 3 out of turn, 4 the sender is too old, 5 the other is too old, 6 no answer, 7 an unknown phone, 8 a removed device, 9 couldn't sign, 10 not kept.

A message from a device that hasn't proved itself is at most 1,024 bytes, either way. After that it is at most ``HandOverWire/longestMessage``, which both apps
give the radio as its limit. The signed texts start with `fernlet-coach|hand-over|` and what they are for, and are otherwise built as in a pairing.

**Room for later.** `20` to `2F` and `A0` to `AF` are free, and so is what is left of `10` to `1F` and `90` to `9F` for files. They are unknown now. Adding one raises ``HandOverVersion``.

## Versions

This is version 2. Version 1 had no files, copies or trainee's id, and 32 bytes for the receiving key, which no coach ever had in it.

Both devices must have the same version. There is no agreeing on an older one. Each reads the other's from the first bytes, says its own by hanging up with a message of its own version, and knows which of the two is
older. Before step 4 nobody has proved anything, so on the coach's device this is a note beside the waiting and not an end.

A newer plan format isn't another version of the hand-over: that item alone is answered with "needs an update".

## How it ends

| What happened | Then |
| --- | --- |
| Somebody calls who doesn't prove to be one of the phones, is too slow (10 seconds a step), or can't be read | They are told why and hung up on. The coach's device goes on waiting |
| Somebody else calls while the coach's device is with one | They are hung up on without a word |
| The coach's device doesn't prove it has the key, or is on the list of those taken off | It ends on the phone |
| The coach's device says nothing for 30 seconds after the phone connected | It ends on the phone. Not straight after a pairing: the coach may still be saying who this is |
| Anything out of turn, twice, or that can't be read, after step 4 | It ends on both |
| No word about an item for 60 seconds, not counting a question to the trainee | It ends on the coach's device |
| The connection is lost | Both wait. Only the same phone can come back |
| "Done", and no goodbye within 5 seconds | It is finished all the same |

## What it doesn't prove

- **Who holds the device.** Whoever has the coach's lasting key is the coach to a phone, and a thief can say any device mark. The list of removed devices stops an honest copy of the app, not a stolen key. For that the
  coach makes a new key and pairs again.
- **That an answer is true.** The phone says that it saved a plan.
- **That a stopped or refused hand-over says why truthfully**, when the other device hadn't proved itself.
- **Freedom from being disturbed.** Someone near by can call first, again and again.
- **Anything, if the mark isn't one**, as in a pairing.

## What a review must look at

1. That the coach's signature in step 3 names no phone. A phone is bound to that coach only by its own signature in step 4.
2. That what follows step 4 relies on the connection alone: its encryption, its order, and that ProximityKit's connection ends where the mark says, also after a return.
3. The mark staying the same after a drop, and whether the two numbers are enough to keep an old hello out.
4. What a caller learns from the coach's signature in step 3.
5. The rule for two standings with the same edition, and what a device with an old one can still do. A device with the coach's key can say the highest edition there is, and then no later one is saved.
6. What is parsed after step 4 and by what: the frame here, then the JSON in `FernletCoachLink`.
7. Two hand-overs that overlap with a slow save on the phone, and the rule that an app tells of a lost connection before it tells of the next.
8. The question about a coach with a new key: that nothing is kept or read before yes, and what a coach's device can still make of a phone that asks without end.
9. What is parsed from a phone after step 4, now that its messages may be long: the words about files here, then the check-in in <doc:CheckInFormat>.
10. The small-order keys named in <doc:PairingFormat>, here for both lasting keys.
