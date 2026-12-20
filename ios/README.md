# Allaat — iOS keyboard

The app and keyboard are called **Allaat** ("pen"). The project, targets and
folder and target names still carry the working name Kukkuniiaat — Oqaasileriffik's
analyser it is built on — until the publishing identifiers are chosen.

A Greenlandic keyboard with word prediction. Two targets:

| target | what it is |
|---|---|
| `Kukkuniiaat` | container app: setup instructions, credits, and a live preview of the keyboard |
| `KukkuniiaatKeyboard` | the keyboard extension itself |

Both depend on the local Swift package next door: `KalaallisutEngine` (prediction)
and `KeyboardUI` (the keyboard, shared so the app preview and the extension run
the same code and cannot drift apart).

```bash
cd ios
xcodebuild -scheme Kukkuniiaat -sdk iphonesimulator build CODE_SIGNING_ALLOWED=NO
```

Open `Kukkuniiaat.xcodeproj` in Xcode to run it. You will need to set your own
development team for signing.

## Trying the keyboard

Enabling a third-party keyboard means a trip through Settings, which is slow to
iterate on and hides the keyboard from anyone just opening the app. So the
container app hosts the real `KeyboardPanel` against a local text view:

**Try it → Open the keyboard**

Two launch arguments shortcut the loop when working on the layout:

```bash
xcrun simctl launch booted com.allaat.app \
  -showKeyboardPreview -prefill "Nuummi illoqarfi"
```

`-showKeyboardPreview` opens straight into the keyboard; `-prefill` seeds the
text field so the suggestion strip has something to predict from. The preview
does not learn words (they would never reach the real keyboard);
`-previewLearning` gives it a throwaway store for testing that code.

To use it for real: **Settings → General → Keyboard → Keyboards → Add New
Keyboard… → Allaat**, then switch with the 🌐 key.

### Simulator caveat

The iOS 27 **simulator does not list third-party keyboards** in Add New Keyboard,
even when the extension is correctly installed and registered. Confirm registration
with:

```bash
xcrun simctl spawn booted pluginkit -m -p com.apple.keyboard-service -vvv
```

If it appears there with `SDK = com.apple.keyboard-service`, the extension is fine
and Settings is the problem. (`xcrun simctl listapps` never lists plugins, so its
absence there means nothing.) Use the in-app preview for iterating, and a real
device to test the extension itself.

## Running on your own iPhone

1. Open `ios/Kukkuniiaat.xcodeproj` in Xcode.
2. **Change the bundle identifiers** — `com.allaat.*` belongs to the Allaat publisher and is
   not yours. Pick something like `com.yourname.kukkuniiaat`. The extension's ID
   **must** be the app's ID plus a suffix: `com.yourname.kukkuniiaat.keyboard`.
   iOS refuses to load an extension whose ID is not prefixed by its container's.
3. For **each** of the two targets → *Signing & Capabilities* → tick *Automatically
   manage signing* and pick your Team. A free Apple ID works.
4. Plug the iPhone in, trust the computer, select it as the run destination, ⌘R.
5. On the iPhone: *Settings → General → VPN & Device Management* → trust your
   developer certificate. (Only needed for a free Apple ID.)
6. *Settings → General → Keyboard → Keyboards → Add New Keyboard… → Allaat.*
7. In any app, hold or tap 🌐 to switch to it.

With a **free** Apple ID the signing certificate expires after **7 days** and the
keyboard stops working until you rebuild from Xcode. A paid Developer Program
account ($99/yr) extends that to a year. Either way this is side-loading to your
own device, which is unaffected by the GPL/App Store conflict described in the
[top-level README](../README.md).

## Privacy

`RequestsOpenAccess` is **true**, for one reason: iOS silently blocks haptic
feedback in keyboard extensions without Full Access. It is not used for anything
else — there is no network code anywhere in the extension. The data files are
memory-mapped from the extension's own bundle. Nothing typed leaves the phone.

What the keyboard stores, all in its own on-device storage: the emoji Recents
and chosen skin tones, and **personal learning** — single words the user types
or picks, with a fading score, so their own words rank first. This is what App
Review 4.4.1 permits ("collect user activity only to enhance the functionality
of the user's keyboard extension on the iOS device"): never sentences, never
transmitted, only words the analyser accepts — or, for names and colloquial
forms it lacks, words typed three times (replacing one with a spelling
correction forgets it) — and not in search / address bars,
email / URL / number / code / card fields, or where the app switched off
autocorrection, inline predictions or Writing Tools. iOS gives third-party
keyboards no private-browsing signal (UITextInputTraits has none, checked in the
iOS 27 SDK), so excluding search bars is what covers browsing. The app's *Field
check* section lists the traits of the last fields the keyboard appeared in —
never their text — to see what a host app like Safari reports. The app has a *Learn
from my typing* switch and *Forget learned words* (a token the keyboard acts on
next time it appears, since the app cannot reach the keyboard's storage). The
App Store privacy label can therefore state *Data Not Collected*.
This is a constraint worth keeping: a keyboard sees everything its user types,
and one that can phone home is one nobody should install.

## Layout

Plain QWERTY with the middle row indented, as on the system keyboard. Greenland
uses the Danish keyboard, but Kalaallisut rarely needs æ ø å — they turn up only
in Danish names and loanwords — so instead of taking key space they sit under a
long press, like accents on the system keyboard: hold **a** for å æ, **o** for ø.
The space bar shows *allaannarit* when the keyboard appears, then shrinks it into
the corner as the language code **KL** (as the system keyboard does with its
name and "DA EN" / "IU"); typing skips straight to the code.

The bottom row matches the system keyboard: `123`, emoji, (globe, only where iOS
asks for one), space, return. There is no full-stop key on the letters — two
spaces type ". ", and "." is on `123`.

**Space-bar trackpad.** Hold the space bar for about half a second and the
letters blank out (with a haptic tap); sliding left or right then moves the
cursor a character per 8 pt, and lifting types no space — as on the system
keyboard. Third-party keyboards can only move the cursor by characters
(`adjustTextPosition`), so it goes back and forth, not between lines.

**Number pad.** Hold `123` and a number pad (7 8 9 / 4 5 6 / 1 2 3 / , 0 ›)
slides in from the right while the letters move left and stay usable; `›`
slides it away, and a plain tap on `123` still opens the number plane. The
key by the 0 is a comma, the decimal mark in Greenland and Denmark.

**Place names** (the app's switch, on by default). The analyser knows nearly
all of Greenland's towns and settlements but ranks long names late —
*Ittoqqortoormiit* came up only after 11 of its 16 letters. With the switch on,
three letters of a capitalised word that begin a town or settlement put that
name in the middle slot (`PlaceNames.swift`, towns first); Narsarmijit, which
the analyser lacks, comes from the list. Off, predictions come from the
analyser alone. Inflected forms (Nuummi, Sisimiunut) always do.

**Forgiving slips** (the app's switch, on by default). As Gboard treats each
tap as "this key, or perhaps a neighbour", the typed letters are also tried
with one likely slip undone — a neighbouring key, e/i, o/u, k/q, a doubled
letter missed or added, two letters swapped — and the completions compete on
the usual ranking plus a penalty (`Slips.swift`, `slipeval`). On 400
evaluation words: clean typing unchanged (98.8% offered early), a wrong
neighbouring key 0% → 90%, a missed double letter 0% → 88%; about 0.2 ms
per keystroke.

**Undone suggestions.** A suggestion picked and deleted at once moves to the
last slot; twice, and it is no longer offered (as on the system keyboard).
Stored with the learned words, fading the same way; follows the learning
switch and *Forget learned words*.

**Click sound** (the app's picker: iOS, New, Soft, Off). iOS is the classic
iPhone keyboard click (key_press_click / _delete / _modifier) and New iOS 27's
fuller one (keyboard_press_normal / _delete / _clear); `playInputClick()`
stays silent here and the files as stored sound quieter than the system
keyboard plays them, so both are read from the phone's own system folder and
brought to a −10 dBFS peak in a temporary copy (matched by ear against the
system keyboard; nothing of Apple's ships in the app). Soft is Allaat's own
deep, dull, quiet click in the spirit of the Windows Phone keyboard,
synthesised by `tools/sounds/make_clicks.py` (the original is Microsoft's and
cannot be shipped); a copy is kept in `design/sounds/soft-keep/`. Letters,
space / return / modifiers and delete each have a variant. Key sounds need
Full Access (iOS's rule) and follow the silent switch.

**Themes** (the app's picker: iOS 27, Glass, Flat). *iOS 27* copies the
system keyboard, measured from it in the iOS 27 simulator (the app's preview
takes `-systemKeyboardPreview` to show the system keyboard in the same place
for comparing, and `-theme ios|glass|flat`): every key one solid colour —
white on RGB 226 227 232 in light mode, RGB 68 on RGB 32 in dark — function
keys the same colour as letters, no rim, highlight or shadow, the system's
symbols (shift / shift.fill, delete.left, return.left), keys 3 pt further
from the screen edges, and presses that darken without shrinking. *iOS 27 Glass* matches Apple's keyboard on a real iPhone, where it is
see-through glass tinted by the wallpaper (measured on an iPhone Air, dark
mode, light wallpaper: keys 81 over a 50 panel, against 68 over 32 on the
simulator's black): the background is left clear so the system's live glass
shows through, and the keys are a light veil over it (white at 15% in dark
mode) — at the render cost found earlier, so it is the slower theme.
*Glass*
is the static Liquid Glass look; *Flat* the earlier flat keys. Until a theme
is chosen, the older glass switch decides between Glass and Flat.

**Number fields.** On iOS 27 a field that asks for numbers only — number pad
or decimal pad, like phone-number fields — always gets the system keyboard,
whichever keyboard is active (checked on an iPhone Air: Allaat in the text
field, Apple's pad in the number fields, nothing in Allaat's touch log). So
Allaat's own number pad for such fields (`KeyPlane.numberPad`, hold `,` or `0`
for calculator order) only appears where iOS hands them over; the
numbers-and-punctuation type does reach Allaat and opens on 123. For numbers
inside text, holding 123 slides in a number pad, in calculator order
(7 8 9 on top) by default; holding its `,` switches to 1 2 3 on top and back,
and both pads share the choice. The preview takes `-keyboardType decimal|number|numbers`.

**Passwords.** Only the system keyboard can offer Password AutoFill — a
keyboard extension never gets near the password store. In fields the app
marks as username, email or password (`textContentType`) — or that asks
for the email keyboard, as unlabelled web logins do — the empty strip
shows *🔑 Passwords*, which switches to the next keyboard (normally the
system one, where AutoFill waits). iOS lets a keyboard advance only to the
next keyboard in the user's list, not pick the system one.  (Secure password fields never show
Allaat at all: iOS swaps in the system keyboard itself.)

**Emoji.** A third-party keyboard cannot open the system emoji keyboard, so this
one has its own panel: a scrolling grid in Unicode order, category tabs, and
Recents. The list is generated from Unicode's `emoji-test.txt`
(`tools/emoji/gen_emoji.py`), capped at Emoji 17.0 so every glyph renders on iOS
27.0. The grid shows the default yellow form; long-press one of the 330 emoji that
take a skin tone to pick from the five tones, and the grid remembers the choice.
Re-run the generator when iOS gains a new emoji version.

**Emoji suggestions.** A finished word whose stem carries a feeling offers its
emoji in the suggestion strip — *nuannaarpunga* "I'm happy" → 😊, with the
negation *-nngit-* inside the word → 😞 (*nuannaanngilanga*), *ajunngilaq* "fine"
→ 👍. Tapping keeps the word and adds the emoji after it. It is a reviewed stem
list, not a sentiment model: no Greenlandic sentiment data exists to train one,
and Apple's NaturalLanguage sentiment does not cover Kalaallisut. The 32 stems
and their word beginnings were generated and checked with the analyser
(`tools/sentiment/`: edit `candidates.tsv`, run `build_stems.py`,
`check_precision.py`, `gen_swift.py`), then reviewed by a native speaker.

**Spelling suggestions.** When no real word starts with what is being typed —
or a finished word is not one — the strip offers the closest words the analyser
accepts (*angisuuvok* → *angisuuvoq*); tapping replaces the word, also after the
space. Suggestions only: nothing is changed without a tap. The search runs over
the word automaton itself (`SpellCheck.swift`), within two edits, with costs
tuned for Greenlandic: a missing or extra double letter (vowel/consonant
length) and k/q count half, e/i and o/u and neighbouring keys less than other
letters. Apple's on-device model was tested for this and could not correct
Greenlandic at all; the analyser catches what it missed.

**Glass keys.** The *Liquid Glass keys* setting gives the keys the glass look —
translucent, a light rim, a soft highlight — drawn as plain layers, not with a
live `UIGlassEffect` per key. Measured on an iPhone Air with Instruments
(Animation Hitches): live glass on ~33 keys cost the render server 14–16
offscreen passes a frame and put every frame on screen one refresh later
(25 ms from commit to display instead of 16.6 ms). Nothing visibly stuttered,
but every key felt slightly late. The keyboard's background is opaque in both
modes too: a clear one let iOS's own live glass material behind the keyboard show
through and render on every keystroke. Glass and flat keys press the same way.
Only the rare long-press popups use real glass.

**iPad.** A full-width iPad keyboard gets the iPad arrangement, as on the
system keyboard: delete ends the top row, a wide return ends the middle one,
shift sits on both sides of the bottom letters with `,` and `.` beside them
(hold for `!` and `?`), and the bottom row has `123` on both sides of the space
bar and a key that hides the keyboard. The keys are taller (66 pt, 86 pt in
landscape). The iPad's small floating keyboard keeps the iPhone arrangement,
as Apple's does. With a hardware keyboard attached, iPadOS does not pass key
presses to third-party keyboards, so there are no suggestions then.

**Swipe typing.** Draw a word across the letters (the app's *Swipe to type*
switch, on by default). `Swipe.swift` decodes a finger path by
walking the word automaton, so every candidate is a word the analyser accepts —
Greenlandic has no finite word list to match paths against. Each letter is
placed where the path comes closest to its key, in order; a doubled letter
shares its twin's place (a swipe cannot show length). Words score by key
distance, how far the path strays from and runs beyond the straight line
between letters, and morphological cost. `swipeeval` (in the package) tests
it on generated paths for 2,000 of the evaluation words:

| finger error | first | top 3 | decode time, 95% / worst (Mac) |
|---|---|---|---|
| none | 74.2% | 94.2% | 6 ms / 48 ms |
| 0.2 keys (~8 pt) | 64.5% | 87.2% | 23 ms / 77 ms |
| 0.3 keys (~12 pt) | 47.2% | 65.5% | 55 ms / 145 ms |

About 12% of words share their exact key path with another word (they differ
only in a doubled letter), which only word ranking can decide.
In the keyboard: a touch that starts on a letter, with no other key held,
becomes a swipe once it moves 1.2 key widths — further than a tap drifts or a
slide to the neighbouring key (fixing a mistap) goes — so taps, fast rolling
typing and long-press for å æ ø are unchanged. A trail follows the finger; on
lift the path is decoded off the main thread and the best word typed (with a
space first after another word, capitalised at a sentence start), the other
readings go in the strip (picking one replaces it), and the next delete
removes the whole swiped word, as on the system keyboard. Names swipe too
(a capital costs a little, so an ordinary word wins when both fit).
The decoder reads the key positions from the keys on screen, so the iPad
arrangement (and the iPad's floating keyboard) swipes the same way.

Layouts are plain data in `KeyLayout.swift`; reshaping the keyboard means editing
that file and nothing else. Key widths are expressed relative to the first key in
each row, so rows stay aligned at any device width.

## Memory

A keyboard extension is killed around 60–80 MB. The automaton is 34.4 MB and is
mapped, not loaded — clean, file-backed pages the kernel can evict under pressure
rather than killing the extension. Prediction costs ~0.2 ms against a ~16 ms frame
budget, so it runs synchronously on each keystroke. The emoji panel is created
only when first opened.

## Project file

`Kukkuniiaat.xcodeproj` was generated by a script (kept at `tools/genproj.py`)
using Xcode 16+ synchronized file groups, so source files are picked up from the
folder rather than listed individually. Regenerating is only needed if targets or
build settings change — day-to-day edits need nothing.

Note that `Info.plist` for each target lives in `Support/`, deliberately outside
the synchronized folders: inside them Xcode treats it as both a resource and the
target's `INFOPLIST_FILE`, and the build fails with "Multiple commands produce".
