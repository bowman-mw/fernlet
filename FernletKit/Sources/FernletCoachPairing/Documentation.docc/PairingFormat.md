# Pairing in person

What each step of a pairing proves, what it doesn't, and the bytes it sends.

## Overview

The rules are ``CoachSide`` and ``PhoneSide``. Fernlet runs the phone's side, switched off in every shipping build; the radio, the camera, the screens and the store are the app's.
**An outside review comes before any of this ships.** <doc:HandOverFormat> says how two paired devices know each other again.

## The steps

| | Who | What is sent or shown | What it proves |
| --- | --- | --- | --- |
| 1 | Coach | Sends out its name, a four-digit coach number and the version | Nothing. Anyone near by can send the same |
| 2 | Phone | The trainee's name and a throwaway key, signed by that key | That the caller has that key, on this connection, and picked this name and number |
| 3 | Coach | After the coach says yes to that caller: a throwaway key of its own, signed by it | That the answer is to this phone, on this connection. Not yet that it is the coach |
| 4 | Coach's screen | The code: the fingerprint of the coach's lasting key, and a new secret | Whoever reads the screen has both |
| 5 | Phone | A proof made with the secret, and a **cover**: a hash of a random number the phone made for this scan. The proof is made over the cover too | That this phone read the code that is on the screen now, that both devices saw the same facts, and that the phone has settled on its number |
| 6 | Coach | Its lasting public key and a random number of its own. The key signs the facts, the proof, the cover and that number | That this is the device whose screen was read |
| 7 | Phone | The number that was covered | Checked against the cover: that the phone didn't pick it after seeing the coach's |
| 8 | Both screens | A six-digit safety code, made with the secret from the facts, the proof, the cover and both numbers | To the two people: that these two devices are paired with each other |
| 9 | Both | "They match", signed | That each person said yes |
| 10 | Phone | Its lasting key, signed by the throwaway key and by itself | That the key belongs to the phone that read the code, and that the phone has it |
| 11 | Coach | Saves the phone's key. Once that has worked, signs that it has it | The phone then saves the coach's key |

**The mark** is ProximityKit's `binding`: 32 bytes that the two devices work out from the keys and random numbers of their first join. It belongs to the **pair**, so it
is the same when they lose each other and connect again. A pairing starts over after a drop, with a new throwaway key of the coach's, a new code and a new cover, so
nothing proved before the drop fits. The phone's own request does fit again, and lets in nobody but the phone the coach already said yes to. The coach's old yes fits too, and leads to a proof the coach refuses.

**The coach's name** in the facts is the name as the radio lists it, cleaned and shortened, on both devices. With another one nothing fits, and the pairing ends.

**The facts** are the version, the mark, the coach's name and number, the trainee's name, both throwaway keys and the
fingerprint. Each device writes them down from what it saw itself. They are never sent together, so a difference shows as a proof or a
signature that doesn't fit. Everything signed from step 9 on also names the proof, the cover and both numbers.

**No key is given out for saving before both people said yes.** But one thing is known sooner: **the coach's lasting public key goes to a phone that
proved it read the code, in step 6, before anyone has said yes.** The phone can't check the signature without it. It is a public
key and lets nobody do anything as the coach, but it is the same for every trainee, so whoever has it can recognise this coach by it later. The code on
the screen, which holds its fingerprint, gives away as much. The secret is in no message.

## Trying to be in the middle

E is someone who is the phone to the real coach **and** the coach to the trainee's phone, both at once, and can see the coach's screen.

- **The trainee reads the real coach's screen.** E's pair with the trainee's phone has another mark and other facts than E's to the coach. E needs the real
  coach's signature over them, and the real coach only signs its own. The trainee's phone shows no safety code.
- **The trainee reads E's screen**, with E's key and a secret E chose. Now only the safety code is left, and E wants both screens to show the same six
  digits. On each side something that E can't know goes in after E has settled everything of its own:
  - *To the coach*, E must cover its number before the coach's number is made. The secret is the coach's.
  - *To the trainee*, E must fix the secret at the scan, and its number in step 6, before the trainee's phone opens its own. E sees the cover
    before that, so the number itself has to go into the digits, not only its cover.
- **In whichever order E runs the two**, the digits that come last are out of E's hands:
  - *The coach's side first.* E knows the coach's digits from step 6 on, and then has to choose the secret and number for the trainee without the
    trainee's number.
  - *The trainee's side first.* E knows the trainee's digits after step 7, and then has to cover a number without the coach's.
  - *One side stopped halfway while the other goes on.* Stopped after a cover, the number under it can't change, and nothing about the other's
    number can be read from its cover. Stopped after step 6, all that E chooses there is chosen. Stopped before the cover, it is as if that side came second.
- **Passing things on.** A cover, a proof, a number or a signature from one side doesn't fit on the other: each is made over the
  facts of its own pair. A side's own bytes sent back to it fit nothing either: every use has its own label.
- **Trying again.** E may break off when the digits don't match. On the coach's side the next try takes the coach's yes
  and a new code. On the trainee's side it takes no yes: E can drop the connection, call the phone back and accept by itself, and the camera reads E's next
  code if it is held in front of it. So **the phone reads at most five coach's codes in one pairing**, over all connections, and the sixth ends it.
  Each try has one chance in a million, so all five have one in 200,000. Starting again takes the trainee, who picks the coach from the list again. On the coach's side
  each try takes a tap by the coach, and one pairing takes at most 16 proofs.

Before 2026-12-26's review the numbers weren't there, and E could try secrets until the digits matched, in seconds.
`CoachPairingSafetyCodeTests` does that search, over secrets and over either side's number.

## What it is made of

All of it is CryptoKit's:

- Signatures: Ed25519 (`Curve25519.Signing`).
- The proof: HMAC-SHA256 with a key made from the secret by HKDF-SHA256. It is checked by CryptoKit, in constant time.
- The cover: SHA-256 of the facts and the number. Both numbers and the secret are 32 random bytes.
- The safety code: another HKDF key and HMAC-SHA256, the first eight bytes, modulo 1,000,000.
- The fingerprint: SHA-256, all 32 bytes.
- Every text starts with `fernlet-coach|pairing|` and what it is for, then the version. Each part has its length in front, eight bytes,
  the largest first. The list of uses is `PairingUse`, and a test holds its words.

The code on the screen is `fernlet-coach-pair:1:` and 86 letters: the fingerprint and the secret in URL-safe Base64. One code has one
spelling. Anything longer, shorter or spelled differently isn't read.

The code's text and both numbers don't show what they hold when they are printed or dumped (`Unprinted`).

## The bytes

One message of the transport holds one frame, whole. Numbers have their largest byte first.

| Bytes | What |
| --- | --- |
| 2 | `46 43`, "FC" |
| 1 | The protocol: `50` pairing, `48` hand-over |
| 2 | The version of that protocol, now 1 |
| 1 | The kind |
| 4 | The length of the rest, which has to be exact |
| | The rest |

**The first five bytes are the same in every version**, so any two versions can tell each other apart. Of a message with another version nothing after
the version is read. Lengths with no number in front have one right value: a key, a number, a proof and a cover are 32 bytes, a signature is 64.

| Kind | From | What | The rest |
| --- | --- | --- | --- |
| `01` | Phone | Asks | The name's length (2), 1 to 200 bytes of UTF-8, the throwaway key, a signature |
| `02` | Phone | The proof | The proof, the cover |
| `03` | Phone | Opens its number | The number |
| `04` | Phone | "They match" | A signature |
| `05` | Phone | Its lasting key | The key, a signature by the throwaway key, one by itself |
| `0F` | Phone | Stops | Why (1) |
| `81` | Coach | Accepts | The throwaway key, a signature |
| `82` | Coach | The code ran out | |
| `83` | Coach | Signs | The lasting key, the number, a signature |
| `84` | Coach | "They match" | A signature |
| `85` | Coach | Has the phone's key | A signature |
| `8F` | Coach | Stops | Why (1) |

Why it stops: 1 declined, 2 cancelled, 3 "They're different", 4 the code expired, 5 a wrong proof, 6 not genuine, 7 out of turn, 8 another version, 9 too many tries,
10 no answer, 11 couldn't sign, 12 couldn't save.

Read in this order: whether it is longer than 1,024 bytes, the first two bytes, the protocol, the version, the kind, the length, the parts, and that nothing is left over. A kind
of the other side is unknown here, so a message sent back to its sender is no message. Whatever can't be read counts as a message that shouldn't come now: a caller who hasn't
asked properly is hung up on, and after that the pairing ends.

`CoachPairingWireTests` holds the bytes of every message and of the texts that are signed. They are never changed.

## How it ends

| What happened | Then |
| --- | --- |
| The coach says no; either cancels; either says "They're different" | It ends on both |
| A wrong proof | It ends, and the secret is used up |
| A number that doesn't fit its cover; a cover used before; a wrong signature; a message that shouldn't come now, or comes twice | It ends |
| Five minutes pass before the proof, or the clock goes backwards | That code never works again. The coach can show a new one on the same connection |
| The phone doesn't open its number within 30 seconds, or the coach's device doesn't say within 30 that it saved | It ends |
| A phone with another version calls | It is told and hung up on. The coach goes on waiting, with a note that one called. There is no agreeing on an older version |
| A phone connects and says nothing for ten seconds, or doesn't ask properly | It is hung up on, and the coach goes on waiting |
| A phone goes before the coach said yes to it | The coach goes on waiting, with name and number, for anyone |
| The connection is lost after the coach's yes | Everything else agreed so far is dropped. The coach's device sends out only a mark that the same phone knows, and the phone starts over from step 2 |
| A second phone calls meanwhile | It is hung up on, and nothing it sends changes anything |
| The coach's device can't save | It ends, and the phone is told |
| The phone goes while the coach's device is saving | What was just saved is taken back, if it was new. An earlier pairing with the same phone stays |
| The phone read five codes and is shown a sixth | It ends |
| The phone stops after the coach's device saved and said so: it can't save, its 30 seconds ran out, or the trainee cancelled while that word was on its way | The coach's side stays paired and nothing is deleted. If the phone's word comes, the coach's screen can note that the phone says it hasn't kept the pairing |

## What it doesn't prove

- **Who the person is.** A name is what someone typed. The coach looks at the person in front of them. Two names that look alike can still differ:
  a character that can't be seen is let through beside ones that can.
- **That the coach in the list is the coach.** Someone who sends out the same name and number and is picked learns the name the trainee's Fernlet
  gives, and a throwaway key.
- **Anything, if the mark isn't one.** It must come from the encryption between the two devices, be the same at both ends, and be chosen by
  neither. With a mark that someone can choose, the main protection against someone between the phones is gone.
- **Anything about the digits, if nobody looks at them.** Someone who reads the coach's screen and is the phone the coach let in is stopped by the safety
  code alone, and so is someone whose own screen the trainee scans. A person who taps "They match" without looking pairs with the wrong device.
- **When the two people looked.** Once both codes are shown, nothing sets a time for "They match". The connection has to last.
- **That both saved.** If the very last message is lost, or the phone can't save, the coach's device has the phone's key and the phone has nothing. They
  pair again, after the coach takes the first pairing off. The same if the coach's app is closed after it saved and before it could take a pairing back:
  nothing does it later.
- **That a message about an ending is true**, or that a phone with another version really called. The other device can say anything.
- **Freedom from being disturbed.** Someone near by can call first, again and again, or ask and wait for the coach's no.
- **Secrecy of what is sent.** Names and keys are hidden by the connection's encryption, not by these rules.

## Known, and left as it is

- **An old proof just after a new code ends the pairing.** If a proof for the old code is still on its way when the coach taps "Show a new code", it is a
  wrong proof for the new one. It fails on the safe side, and they start over.
- **Ed25519 keys of small order aren't looked for.** CryptoKit takes them. A phone that uses one harms only its own pairing, as far as was seen: the
  coach's key is held by its fingerprint. The outside review should confirm it.

## What an outside review must look at

1. How ProximityKit makes `binding`: its join, that someone in between gets two different ones, that a device that comes back proves it is the same, and that what is sent is
   encrypted under the same secret. Whether `binding` may stand in for keying material exported from TLS, also when somebody only passes the bytes on.
2. Whether the proof, the cover and the signatures cover everything each step relies on, and whether steps 6 to 11 bind to one scan.
3. The order in steps 5 to 7, and the section "Trying to be in the middle": whether an order of the two sides was missed.
4. The small-order keys above.
5. The phone's lasting key goes over the connection in the open to its other end. Whether it should also be sealed.
6. What the app does when two devices lose each other: the drop has to be told before the return, and nothing that belongs to the old connection after it. ProximityKit sends out its own
   mark for coming back. ``ComeBackMark`` is for a radio that has none.
7. "The bytes" above, and what is read before anything is proved.
8. That the secret, the numbers and the keys stay out of logs, crash reports and screenshots, and how long they stay in memory.

## Which trainee it is

After a pairing the coach says whose phone it is (`PhoneJoining`): a trainee added by name who has no phone, or someone new. A trainee keeps
their random id, and with it everything kept under it. Names are never compared to suggest one. The yes carries both names as the sheet
showed them, and is refused if either is another by then. A trainee who has a phone is refused, and so is a phone that is paired already.
**The list it checks must have every trainee, also those whose details can't be opened on this device**, or a phone that is one of theirs looks free.
