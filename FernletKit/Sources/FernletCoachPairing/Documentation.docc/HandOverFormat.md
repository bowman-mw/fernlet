# Handing things over

How a paired coach's device and trainee's phone know each other again, and how a plan or a recipe goes from one to the other.

## Overview

The rules are ``HandOverCoach`` and ``HandOverPhone``. They run between two devices that saved each other's lasting key in a pairing
(<doc:PairingFormat>), straight after it on the same connection or at any later meeting. Fernlet runs the phone's side, switched off in every shipping build. **An outside review comes before any of this ships.**

## The steps

| | Who | What is sent | What it proves |
| --- | --- | --- | --- |
| 1 | Coach | A new random number | Nothing |
| 2 | Phone | A new random number of its own | Nothing |
| 3 | Coach | A signature by the coach's lasting key over the mark, both numbers and that key | That this is a device with the coach's key, on this connection, now |
| 4 | Phone | Its lasting key for this coach, and a signature by it over the mark, both numbers and both keys | That this is the paired phone, on this connection, now, and that it means this coach |
| 5 | Coach | Which of the coach's devices this is, and how the coach stands: their id, the receiving key and the devices they took off | Nothing more. It counts because of steps 3 and 4 |
| 6 | Phone | The mark of what it has saved of that | That it said so |
| 7 | Coach | One plan or recipe | |
| 8 | Phone | What became of it. Then the next one goes | |
| 9 | Coach | "Nothing more for now", and at the end "done" | |
| 10 | Phone | "Done" | |

**The coach goes first.** Someone who poses as a coach learns a random number and nothing about the phone. Someone who calls the coach's
device learns a signature. With the coach's public key they can tell by it that this is that coach, and the coach's name is in the list anyway. They don't learn
the coach's id, which device it is, or that anything waits to be handed over.

**Why both numbers.** The mark is `ProximityHostedPair.binding`, used as it is. It belongs to the pair and stays the same when two devices lose each other and connect again. The numbers are new each time, so nothing signed before a drop holds after it.

**From step 5 on nothing is signed.** The connection is encrypted between two ends that have just proved who they are, and the transport keeps messages whole and in order.
All of it rests on the mark being that pair's.

## How the coach stands

``CoachStanding`` holds the coach's id, an edition number, the receiving key (none so far) and the devices the coach took off, at most 64. The coach's device says it at every hand-over, before
anything else, so a new receiving key or a removed device reaches the phone in person by itself.

- The phone saves it only if its edition is higher than the one it has or is saving just then. One of the coach's devices that hasn't heard of the new key yet can't bring the old one back, and hands things over all the same.
- Two devices may each make the same edition. Then the one with the larger mark counts, so every phone ends up with the same one.
- A device that is on the list, the phone's or the new one, is refused.
- The first hand-over is where the phone learns the id. The coach only says it: nothing proves whose it is. Fernlet gives the rules the ids of all its other coaches, and
  an id that belongs to one of them is never just taken. Once a coach's id is known, any other id under this key is refused.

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

The document inside a text link, as `CoachLinkDocuments` in `FernletCoachLink` writes and reads it: the same JSON, without the address and the compression, up to 240 KB. This module
doesn't look inside. Fernlet reads it only now, and refuses one whose own id, kind or coach isn't what the hand-over said. The coach is named by id; a name in it is only shown.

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

"Finish" doesn't wait for what is still under way. What has no final answer stays in ``HandOverCoach/unanswered``, for the next meeting.

## The bytes

The frame is the one in <doc:PairingFormat>, with `48` for the protocol. An id is 16 bytes, a mark and a device 32.

| Kind | From | What | The rest |
| --- | --- | --- | --- |
| `81` | Coach | Greets | The number |
| `82` | Coach | Proves | A signature |
| `83` | Coach | How the coach stands | The device, the coach's id, the edition (4), 0 or 1 (1) and with 1 the receiving key, how many devices were taken off (1), and each, in order |
| `84` | Coach | An item | Its id, `50` plan or `52` recipe, the document |
| `85` | Coach | Nothing more for now | |
| `8E` | Coach | Done | |
| `8F` | Coach | Stops | Why (1) |
| `01` | Phone | Answers | The number |
| `02` | Phone | Proves | The key, a signature |
| `03` | Phone | What it has saved | The mark of the standing |
| `04` | Phone | What became of an item | Its id, the answer (1) |
| `05` | Phone | It is asking the trainee | |
| `0E` | Phone | Done | |
| `0F` | Phone | Stops | Why (1) |

Answers: 1 saved, 2 waiting, 3 left out, 4 already had it, 5 receiving is off, 6 no room, 7 couldn't save, 8 needs an update, 9 can't be read.

Why it stops: 1 cancelled, 2 not genuine, 3 out of turn, 4 the sender is too old, 5 the other is too old, 6 no answer, 7 an unknown phone, 8 a removed device, 9 couldn't sign, 10 not kept.

A message from the phone is at most 1,024 bytes, and so is one from a coach's device that hasn't proved itself. After that it is at most ``HandOverWire/longestMessage``, which both apps
give the radio as its limit. The signed texts start with `fernlet-coach|hand-over|` and what they are for, and are otherwise built as in a pairing.

**Room for later.** `10` to `2F` and `90` to `AF` are kept for large files, check-ins and copies. They are unknown now. Adding one raises ``HandOverVersion``.
`05` and the reason 10 came before any app used the first version, so they didn't raise it. A coach's device without them ends the hand-over as out of turn when a phone asks, and everything else goes as before.

## Versions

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

## What an outside review must look at

1. That the coach's signature in step 3 names no phone. A phone is bound to that coach only by its own signature in step 4.
2. That what follows step 4 relies on the connection alone: its encryption, its order, and that ProximityKit's connection ends where the mark says, also after a return.
3. The mark staying the same after a drop, and whether the two numbers are enough to keep an old hello out.
4. What a caller learns from the coach's signature in step 3.
5. The rule for two standings with the same edition, and what a device with an old one can still do. A device with the coach's key can say the highest edition there is, and then no later one is saved.
6. What is parsed after step 4 and by what: the frame here, then the JSON in `FernletCoachLink`.
7. Two hand-overs that overlap with a slow save on the phone, and the rule that an app tells of a lost connection before it tells of the next.
8. The question about a coach with a new key: that nothing is kept or read before yes, and what a coach's device can still make of a phone that asks without end.
9. The small-order keys named in <doc:PairingFormat>, here for both lasting keys.
