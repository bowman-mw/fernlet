# ``FernletCoachPairing``

How a coach's device and a trainee's phone pair in person, and how the coach then hands things over: the rules for both sides, and the bytes they send.

## Overview

Fernlet runs the phone's side and the Fernlet Coach app the coach's. Both use this one module, so the two can't drift apart. There is no radio, camera, screen or store in it.
**Fernlet runs the phone's side with the feature switched off in every shipping build.**

Each side is a value that can't be copied. The app tells it what happened, with a reading of the continuous clock, and does what comes back, in that order:

- **Pairing**: ``CoachSide`` with ``CoachEvent``, ``CoachAction`` and ``CoachStage``; ``PhoneSide`` with ``PhoneEvent``, ``PhoneAction`` and ``PhoneStage``. ``PhoneJoining`` then puts the phone with a trainee.
- **Handing over**: ``HandOverCoach`` and ``HandOverPhone``, each with its own events, actions and stage. Files in pieces go by ``HandOverFileEvent`` and ``HandOverFileAction``, the same on both.

Beside them are the things that also go without a meeting: ``CheckInFile``, ``NewKeyNotice`` and the ``LinkSignature``.

<doc:PairingFormat>, <doc:HandOverFormat> and <doc:CheckInFormat> say what each step proves and hold the bytes.

### Using it over a radio

- Both apps meet under ``CoachMeetingNames``: the service type, which both list under `NSBonjourServices`, the ALPN, the four labels of ProximityKit's hosted session, and how many
  characters of a name are kept. The coach's device hosts and is listed; the phone looks and dials.
- The ``ConnectionMark`` is ProximityKit's `ProximityHostedPair.binding`: 32 bytes that the two devices know, nobody else does, and neither chose. Everything rests on it. It stays the same when
  the two come back to each other, so say `dropped` before the next `called` or `connected`, and leave out whatever still comes from the old connection.
- The coach's name in ``CoachSide`` and in the ``Invitation`` is the name as the radio lists it. The version in the invitation is ``PairingVersion/current``: the list doesn't say it, and the first message does.
- Show the ``SafetyCode`` of these rules and never the radio's own number.
- A pairing message is sent as its `bytes`. A hand-over's actions hold the bytes already. What arrives goes in with the event `received`, unread.
- Give the radio ``HandOverWire/longestMessage`` as its limit for one message, in both apps.
- After a pairing the hand-over goes on over the same connection. ``CoachWireProtocol/init(of:)`` says which of the two sides a message is for. Keep a hand-over message that arrives while the phone is still
  saving the coach, and give it to the hand-over then.
- When ``HandOverPhoneAction/ask(_:)`` comes, take the coach who was just paired out of the saved ones before the page is up, and hold their key in memory only. Until the trainee says yes they aren't a second
  coach, and an app that is closed meanwhile has kept nothing.
- The coach's app keeps ``PairedPhone/key`` and ``PairedPhone/name``, and makes the phone from them again with ``PairedPhone/init(kept:name:)``.
- For a file, do each ``HandOverFileAction`` in turn and answer it, those of one file in the order they came. Write a piece where it says, and cut off what is behind it. Keep what is there of a file under all of its
  ``HandOverFile``, and never open it before ``HandOverFileAction/take(_:)``.
- Send `timePassed` every second or so while there is a connection.

### Invariants

- No lasting key is given out for saving before both people said that the safety codes match.
- Nothing about a trainee, a coach's id or an item is said to a device that hasn't proved who it is.
- Words that are signed, kinds and numbers on the wire are never changed or used again. Another meaning is another version, and both devices need the same one.
- A name is only shown. A phone and a coach are known by key and id.

### Position relative to the walls

On the **S3 wall**: outside it. It imports Foundation and CryptoKit, depends on no module of the package, and nothing sealed can reach it. On the **no-tracking wall**: it holds no HTTP client and names no
address. On the **localization wall**: every string here is a token. The companion background refresh may not import it.

It builds for iOS 27 and native macOS 26 (it is in the package's `MacReady` product) and has a library product of its own, so the Coach app links it without the umbrella.

## Topics

### What is proved, and the bytes

- <doc:PairingFormat>
- <doc:HandOverFormat>
- <doc:CheckInFormat>

### Pairing

- ``CoachSide``
- ``PhoneSide``
- ``Invitation``
- ``ConnectionMark``
- ``SafetyCode``
- ``PairingEnding``
- ``PhoneMessage``
- ``CoachMessage``

### Which trainee it is

- ``PhoneJoining``
- ``KnownTrainee``
- ``JoinConfirmation``

### Handing over

- ``HandOverCoach``
- ``HandOverPhone``
- ``HandOverItem``
- ``HandOverReply``
- ``HandOverEnding``
- ``CoachStanding``
- ``CoachDeviceMark``
- ``KnownCoach``

### Files in pieces

- ``HandOverFile``
- ``HandOverFileEvent``
- ``HandOverFileAction``
- ``HandOverFileReply``
- ``HandOverFileProgress``
- ``HandOverFileHash``

### Check-ins and copies

- ``CheckIn``
- ``CheckInFile``
- ``CheckInLimits``
- ``CopyDocument``
- ``Measured``
- ``Amount``
- ``CalendarDay``

### The receiving key, and what the coach signs

- ``ReceivingKey``
- ``ReceivingPrivateKey``
- ``NewKeyNotice``
- ``AcceptedKey``
- ``KeyNumber``
- ``LinkSignature``

### On the wire

- ``CoachMeetingNames``
- ``CoachWireProtocol``
- ``HandOverWire``
- ``WireFailure``
