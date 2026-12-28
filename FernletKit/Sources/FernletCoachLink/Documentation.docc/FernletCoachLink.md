# ``FernletCoachLink``

A coach's workout plan or recipe as one link: the Coach app writes it, Fernlet and the website read it.

## Overview

A link looks like `https://fernlet.com/plan/#v1.…` or `https://fernlet.com/recipe/#v1.…`, or the same after
Fernlet's own scheme, `fernlet://plan/#v1.…`. The whole plan or recipe is in the address, so there is no
upload, no account and no server copy. It all comes after the "#", which a browser never sends: **a web
server sees only `/plan/` or `/recipe/`**, never what is inside. This module makes no request itself.

``CoachLinkWriter`` makes the address of a ``CoachLink`` and ``CoachLinkReader`` reads one. Fernlet only
reads. Both are pure functions over values: nothing here opens a page, saves a plan or remembers a link.

### What a link proves

By itself, nothing. ``CoachLink/coach`` is what the link says, and anyone can type a name. The checksum catches a link
that was cut or changed by accident, not one made up on purpose.

A link the coach signed proves more to a phone that was paired with them. ``CoachLink/origin(among:)`` looks at the signature with the key from the pairing, and then at ``CoachLink/addressee``:

- **Yours, someone else's, or anyone's**: it is this coach's, and made for the trainee whose phone this is, for another one, or for nobody in particular. A link that is sent on to another trainee's phone is someone else's there.
- **Can't tell whose**: it is this coach's and made for one trainee, and this phone hasn't heard yet what the coach calls its own. The next hand-over says it.
- **Nobody known**: not signed, or not with the key of the coach it names. An app treats it as coming from a stranger.

None of it vouches for the name. An app shows the one it has saved for the coach's id, also on the plan or recipe itself.

All of a coach's devices sign with one key. So a link from a device the coach has taken off since still counts, and one signed with a key the coach had before is from nobody known.

### The format, version 1

- **Address.** Exactly the two https addresses and the two `fernlet://` ones. No port, user or query; the
  slash before the "#" may be missing.
- **Text.** `v1.` and then unpadded base64url with a "_" put in after every
  ``CoachLinkLimits/charactersBetweenSeparators`` characters, never after the last ones. Messages finds
  links as `NSDataDetector` does, which cuts about one long base64url run in a hundred; regular separators
  stop that. "_" is in the alphabet too, so a reader takes separators out by place (64, 129, 194, …).
- **Frame.** `0x43`, the frame version `0x01`, the kind (`0x50` plan, `0x52` recipe), the document's length
  as a big-endian `UInt16`, the first four bytes of the document's SHA-256, then the document as raw DEFLATE.
- **Document.** JSON with sorted keys: `format` (`fernlet.coach.link`), `version`, `id`, `made` (whole
  seconds since 1970), `coach` (`id`, `name`), `to`, `newVideos`, `proof`, and one of `plan` and `recipe`. The coach
  is written once, so a plan's own coach fields are empty in the link and filled from `coach` when it is
  read. `to` is the trainee's id, never a name.
- **Proof.** `proof` is an Ed25519 signature in unpadded base64url. It is over the whole document as it is sent, with nothing between the quotes of `proof`, which has to be there exactly once. A
  Fernlet or a website from before it leaves the key out and opens the link as it always did. Signing and naming a trainee take about 150 characters of a link.

These names and bytes are frozen: links already sent have to keep opening, and the website reads the same
ones. `CoachLinkFormatTests` pins one link of each kind.

### Reading

Checks run in one order, so each link gets the most useful answer: the address
(``CoachLinkReadFailure/notACoachLink``), the text and the frame (``CoachLinkReadFailure/incomplete``), a
newer version of the text, the frame, the document or the plan (``CoachLinkReadFailure/needsUpdate``), and
last its age (``CoachLinkReadFailure/expired(kind:)``). A failure carries nothing of the content.

The inflate is bounded by `FernletExchange`'s own helper: the declared length is held to
``CoachLinkLimits/maxDocumentBytes`` first and is then the most that may come out. The plan and the recipe
decode through their own bounded decoders. A plan that reads is **not yet a plan to import**: the app's
review still has to run `CoachPlan.validate(knownExerciseNames:)` and its safety check.

``CoachLinkReader/digest(_:)`` names a link without saying what is in it, the same for both forms of the
address.

### Writing

A finished address is at most ``CoachLinkLimits/maxAddressCharacters`` characters, opens with the reader's
own code, and is found whole by `NSDataDetector` alone and in a sentence, or it is not handed back.
Punctuation typed straight after a long link ("….", "…,") still makes the detector cut it, whatever the
format; put a space or a new line after a link.

### Without an address

``CoachLinkDocuments`` writes and reads the document alone, for a coach who hands a plan or a recipe over in person (`FernletCoachPairing`). It may be up to
``CoachLinkDocuments/maxBytes`` long, never expires, and has to name the coach by the id of the one who is handing it over.

### A coach's new receiving key

``CoachKeyLink`` packs a `NewKeyNotice` in the same way behind `/coach-key/`. It isn't a ``CoachLink``, and a Fernlet from before it doesn't open one.

### Position relative to the walls

On the **S3 wall**: a portable, non-walled target over `FernletDomainModel`, `FernletExchange` and `FernletCoachPairing` alone. It
must never depend on a `Private*` store, `AIProviders`, `CloudKitSync` or a module that holds HealthKit. On
the **no-tracking wall**: it names `fernlet.com` to recognise its own links and holds no HTTP client. On the
**localization wall**: every string here is a token. The companion background refresh may not import it.

It builds for iOS 27 and native macOS 26 (it is in the package's `MacReady` product) and has a library
product of its own, so the Coach app links it without the umbrella.

## Topics

### The link

- ``CoachLink``
- ``CoachLinkContent``
- ``CoachLinkKind``
- ``CoachLinkCoach``

### Making and reading

- ``CoachLinkWriter``
- ``CoachLinkMakeFailure``
- ``CoachLinkReader``
- ``CoachLinkReadFailure``
- ``CoachLinkLimits``
- ``CoachLinkDocuments``

### Who it is from

- ``CoachLinkOrigin``
- ``CoachLinkKnownCoach``
- ``CoachLinkProof``
- ``CoachKeyLink``
