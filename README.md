# Mina

A baby log for two phones, from birth to the third birthday. Feeds, diapers, sleep and
more, logged by tap, by widget, on an Apple Watch, or by telling Siri; shared through
iCloud so every caregiver sees the same log; a feed alarm and a "who's on" handoff for the nights; a calendar and
searchable history to look back; an age-based guide for what to expect; and an
on-device Ask that answers questions about her log without anything leaving the
phone. Free, open source, no accounts, no servers. Mina runs on iPad too, in any orientation.

Website and privacy policy: https://alaarab.github.io/mina/ · App Store listing copy: [docs/store/listing.md](docs/store/listing.md)

## Build

Needs a Mac with Xcode 26, whose SDK has what the feed alarm and Ask use, and
[XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`). The project
file isn't in the repository: `xcodegen generate` makes it from `project.yml`, and again
after a file is added.

For the simulator no Apple Developer team is needed. The last two settings stand in for
one, as in CI, and `xcrun simctl list devices available` names the simulators you have:

```sh
xcodegen generate
xcodebuild test -project Mina.xcodeproj -scheme Mina -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
  CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM=MINATEST01
```

The scheme `AgeSupport` runs the UI tests as well. The logic, the log and what Ask says
can be tested without a simulator, too, and without a Mac: see [Tests](#tests).

For an iPhone you need a paid team (CloudKit needs one). Put it in `Local.xcconfig`:

```sh
cp Local.xcconfig.example Local.xcconfig   # then edit DEVELOPMENT_TEAM
xcodegen generate
open Mina.xcodeproj
```

Or build it from the terminal:

```sh
xcodebuild -project Mina.xcodeproj -scheme Mina -destination 'generic/platform=iOS' -allowProvisioningUpdates build
```

The identifiers in the project belong to the app in the App Store, and Apple gives them
to one team only. With your own, change `com.alaarab.mina` everywhere in `project.yml`
(the three bundle ids, the watch's companion, the App Group and the iCloud container), the
group also in `Mina/App/Preferences.swift` and `scripts/test-age-core.py`, and the
container also in `Mina/Data/PersistenceController.swift`. Please leave that out of a
pull request.

(On the maintainer's Mac, `~/Projects/deploy-ios-apps.sh Mina` builds and installs it with
other apps. That script isn't in this repository.)

### Tests

Most tests also run in a few minutes with `python3 scripts/test-age-core.py`, on a Mac or on Linux with Swift installed.
It compiles the app's code against small stand-ins for Apple's frameworks and leaves out by itself what needs more, such as screens.
It finds new code and tests by itself, lists the few tests it leaves to the simulator, and fails if any other didn't run.
When a test needs something the stand-ins lack, it says what and where to add it; `--left-out` lists what it left out of the app.

CI runs both, and `scripts/check-tooling.py` and `scripts/check-release.py` before them.
Those two, the icon and the App Store Connect tools need Python 3.11+ and the locked
dependencies below. The iOS app uses only Apple frameworks; there are no Swift
package or JavaScript dependencies.

```sh
python3 -m venv .venv
.venv/bin/python -m pip install --require-hashes -r requirements.txt
.venv/bin/python scripts/check-tooling.py
.venv/bin/python scripts/check-release.py
```

`PyJWT[crypto]` includes the ES256 signing support used by the App Store Connect
tools. Regenerate the lockfile with [uv](https://docs.astral.sh/uv/):

```sh
uv pip compile requirements.in --upgrade --universal --python-version 3.11 --generate-hashes --output-file requirements.txt
```

## First run on two phones

1. One parent opens the app, enters the name and birthday, and taps **Start …'s log**.
2. Settings → **Share with your partner** → send by Messages.
3. The other parent installs the app, then opens the link. The app opens with
   the shared log. Don't create a second baby on that phone.

Both phones need iCloud signed in. Changes arrive within seconds while the app is open.
In the background a silent push from iCloud wakes it, when iOS allows. An app that was
swiped away gets none, and catches up when it is opened.

The CloudKit schema is created automatically the first time a record is saved
while running a development build. A TestFlight or App Store build would need
the schema deployed to Production in the CloudKit Console first.

## Widgets, controls, the watch and partner alerts

- **Quick log** (medium Home Screen widget): last feed, today's counts, and one-tap
  buttons for the last bottle amount, pee, poop, and sleep/awake.
- **Last feed** (small, plus lock-screen circular/rectangular/inline): time since
  the last feed or how long she's been asleep. On a locked phone iOS shows it too, unless
  Lock Screen widgets are turned off in iOS Settings → Face ID & Passcode → Allow Access
  When Locked.
- **Idea of the day** (small, medium): the idea from Learning & play that Today has that
  day. Where it is too long for small, a shorter one for her age. A tap opens Learning &
  play. Nothing in it comes from the log except, with more than one baby, her name.
- **Controls** (iOS 18 and later): the last bottle amount, a wet diaper, nursing and
  sleep, for Control Center and the Lock Screen. They work without unlocking.
- **Timers on the Lock Screen**: nursing and sleep as they run, with buttons to switch
  sides and to end them. Off until turned on in Settings → Display.
- **Apple Watch**: the last feed, how long she's been asleep, and buttons for the last
  bottle amount, pee, poop and sleep/awake. The iPhone does the logging. A tap made out of
  its reach waits on the watch until the iPhone is near.
- **Partner alerts**: "Mom fed Mina: 4 oz bottle at 2:15 PM" on the other phone,
  while the app is in the background. Several entries arriving together become
  one summary ("Kim logged 3 things for Mina"), only entries from the last
  90 minutes alert, or from the last day for a fever or a medicine that isn't a
  vitamin, and no more than six alerts an hour besides those. Only the phone that's
  on (see Who's on) gets them. Toggle in Settings.

Widgets read the store through the App Group. A tap on one, or on a control, runs in
the app's process, which iOS starts in the background if it has to: that moves the feed
alarm, and iCloud gets the entry as if it had been logged in the app.

## What you can log

Bottle (typed or stepped, every millilitre), nursing (a live timer: pick the
side, switch sides, stop; or enter minutes after the fact), pumping (amount +
side), diaper (wet/dirty/both), sleep (running timer), notes, and under
**Medicine, temperature, food and more**: growth (weight, length, head), medicine (starts
with the name of the one she gets, or a choice of those given lately, never a dose, and
shows when it was last logged), tummy time, bath, food, milk put in or taken out of the
freezer, temperature (with what the Guide says about a fever at her age). Checkups and
vaccines are logged from Visits & vaccines in the Guide. Weight, length and temperature have their own unit setting (pounds and
ounces, inches and °F; or kg, cm and °C), separate from bottle amounts (ounces or
milliliters). A new install starts in US units in the United States and metric
elsewhere, or in the units of the log it joins. Updating never changes them.

When both parents seem to have logged the same thing, the phone that logged it
second asks "Did you both log this?". Nothing is deleted without an answer. For a
medicine that isn't a vitamin it also says whom to call if she had it twice, and it
asks "One dose or two?" when the two are up to an hour apart or the amounts differ.

**One question a visit.** That one about a medicine comes at once. Everything else
Mina would like to know by itself (two logs to merge, a sleep that is too long to be
true, "Did you both log this?", your name, the feed alarm, the Lock Screen timer) comes
one at a time, one each time you open it. From 10 PM to 6 AM, and the first time after
an update, it asks none of them. What's new is a line under Today's log buttons, by
day, until it was read or waved away.

Every entry can be opened from any list to fix the amount, the time (with
±5/15/30 minute nudges), the side, or delete it.

**Photos.** A note or a milestone can carry one picture, from the camera or the
photo library: a keepsake, or the rash and the diaper you want to show the
doctor. The thumbnail sits on the row on Today, the calendar and History; tap it
to see the picture full screen, pinch to zoom, and share the JPEG. Pictures are
downscaled to 1600 px and stripped of every bit of camera metadata (location,
time, device) before they are saved, then sync through iCloud with the rest of
the log. Widgets never show them.

## Feed alarm and partner pushes

Settings → Notifications → **Feed alarm** turns on a real alarm (iOS 26's Alarm
framework): it rings through silent mode and Focus and moves itself to last
feed + your chosen gap (or her predicted next feed) every time a feed is
logged. Stopping the alarm only means you're up; when you open the app it asks
"Did she eat?" with a one-tap Log, so nothing is recorded that didn't happen.
Snooze is 10 minutes. Older iOS keeps the plain notification reminder.
With several children each has her own alarm, and Settings says for whom. A child
past her first birthday starts out without one while there is a baby under a year.

## Who's on

Tap **I'm on** on Today and only your phone rings the alarm and gets partner
alerts; **Hand off** gives it back. Settings → Who's on → Shifts sets a nightly
schedule (blocks can cross midnight) that both phones follow. With nothing set,
both phones get everything. Any number of caregivers can be on the share.

Keep Mina in the background rather than swiping it away: a feed your partner
logs reaches your phone through a silent push, and that is what moves your
alarm. A force-quit app gets no pushes until it is opened again.

## Quiet

The bell on Today pauses this phone: no feed alarm, no feed reminder, no
partner alerts, for an hour, three hours, until 7 AM, or until you turn it
back on. Settings → Quiet adds a nightly window (10 PM to 7 AM by default).
Each phone has its own quiet setting; the alarm re-arms itself when quiet ends.

## Today's goals and the Sunday digest

Today shows goals for her age: feeds, milk by bottle (about 2½ oz per pound a
day from her latest logged weight, or the guide's own amount for her age if that is
more and the weight is over four weeks old; never past 32 oz, since the guide says
more than that is worth mentioning to the doctor), wet and dirty diapers, sleep, and
the gap since the last feed once it nears its limit (when to wake her, in the first two
weeks and until she is back to her birth weight). The rings
know what time of day it is, so three wet diapers at noon is on track and three
at 10 PM is short, and the day's one worry, if any, is spelled out the way the
guide does. Targets follow the guide's ranges unless you set your own under
Settings → Daily goals (a pediatrician's plan), for each child apart. That
worry always names the guide's number for her age, not yours. The lock-screen
widget shows the same numbers, and "how is my baby doing today" includes them.

Sunday at 7 PM, one notification: the week's feeds, bottle amount a day, wet
and dirty diapers, sleep a day, longest stretch, and how it moved since last
week. With more than one baby it has a line for each: feeds first, then as many
of the numbers as fit on the Lock Screen. Built on the phone from the log. Toggle in Settings → Notifications.

## Looking back

- **Calendar**: a month of colored dots; tap a day for its totals and entries.
  The month title is a menu that jumps to any of the last 24 months.
- **History** (magnifier on Calendar): every entry ever, newest first, grouped
  by day, with search (notes, medicine names, who logged it, "wet", "left"…)
  and filters for feeds, diapers, sleep, health and notes. Fetches in batches,
  so years of entries scroll fine.

## Ask

The sparkles button on Today and Trends opens a chat that answers questions
about her log ("is she eating enough for her age?", "how did she sleep this
week?") using Apple's on-device Foundation Models on iOS 26 with Apple
Intelligence. For each question it reads the log afresh: her age, the stage
guidance, your targets, two weeks of totals (today marked as unfinished, days
nobody logged marked as such) and the latest entries, temperatures, medicine and
notes. The last fever, visits, medicine and milestones are in it however old they
are. Nothing leaves the phone. Follow-up questions keep the last few turns.
It answers for the baby on screen: a question that names another one is not
answered from this log, and gets the Guide's lines for that child's age.

A question about a warning sign (fever, breathing, color, waking, vomiting, wet
diapers, jaundice, stool, crying) shows the Guide's own "When to get help" lines
above the answer, word for word, even if the model fails or refuses. The matching
is in `Mina/Features/Ask/AskSafety.swift`; the wording is in `Guidance`.

A question about an emergency (she can't breathe, a seizure, a fall, a swallowed
battery, too much medicine, a burn) shows the matching lines from the Guide's
Emergencies above all of that, with 911 and Poison Control to tap. In her first month
so does a sign of illness in a newborn, such as sleeping more than normal. The matching is
in `Mina/Features/Ask/AskEmergencies.swift`; the wording is in `Emergencies`. Where
the Guide has nothing, as for a rash, Ask says who to call.

The matches are a help, not the promise: they miss many of the ways a frightened parent
says it, and always will. The promise is two things that don't depend on them. A line
above the chat leads to the Guide's Emergencies, whatever was typed. And every question
gets the sentence on who to call unless it is plainly about the log, the app or an
ordinary day (`AskOrdinary.swift`); when in doubt, it isn't ordinary. Spelling, missing
apostrophes and what is about somebody else ("I burned dinner") are handled first, in
`AskWords.swift`.

How long milk keeps ("is this bottle still good"), old milk she drank, the foods and
drinks that aren't for her yet, and safe sleep are answered with the Guide's own lines as
well. About milk the model isn't asked at all (`AskMilk.swift`; the wording and its
sources are in `Mina/Guide/MilkStorage.swift`).

A question about how she learns and grows ("what can I do to help her talk?") is
answered from the ideas and research notes for her age under Learning & play, and
the notes are shown under the answer as written, with how sure they are. "She isn't
rolling yet", "she stopped babbling" and "is she behind?" don't go to the model:
Ask shows who to call, the milestones and the Guide's own line about telling her clinician. That
is in `Mina/Features/Ask/AskDevelopment.swift`; the wording is in `Development`.

On iOS 17 and on phones without Apple Intelligence, the Guide's lines, ideas and
notes are all Ask shows, and it says so. When none match it shows the whole "When to
get help" list and says that isn't a sign that nothing is wrong.

Tap the mic to dictate (on-device speech recognition only) and the speaker to
have answers read aloud; with the speaker on, tapping the mic again to finish
sends the question too.

## More than one baby

Settings → Baby → **Add another baby** (a second child, or twins). Each baby
has its own log, sharing and daily goals; a picker appears when there's more than
one and everything on screen belongs to the selected baby. If you accept a
share after starting a log with the same name on your own phone, Mina offers to
merge your entries into the shared log so nothing is typed twice.

**Remove** in the same place takes out a baby added by mistake, on every device
with your Apple Account. Mina makes a last backup first, and Settings → Automatic
backups can put it back as a log of its own. The only baby can't be removed
(rename her instead), nor one whose log is shared.

## Backup

Settings → Backups of the log exports every entry as a JSON file (AirDrop it, keep it in
Files) and imports one back, adding only entries that aren't already there, so
importing twice or importing a partner's file never duplicates. The shifts are in
the file too; in a new log they are offered again under Shifts, once everyone in
them has logged something there. Do this before
switching between a development build and a TestFlight build: they use
different iCloud environments and don't see each other's data. Photos go in the
file too, as base64 JPEGs, so a log with pictures makes a file of megabytes
rather than kilobytes; the file's `photoCount` and `photoBytes` say how much.

Mina also copies your own log by itself, once a day when something changed:
the last seven copies and one a week for four more weeks. Settings → Automatic
backups shows what a copy has that the log doesn't, and puts it back. The copies
are only on that phone, and a log somebody shared with you is not copied.

## Predictions, trends, milestones

- **Next feed**: median gap of her last feeds (age norm until there are enough), shown on
  Today and, if you turn it on in Settings, a reminder at that time. From six months,
  predictions require enough logged milk feeds; there is no age-based fallback.
- **Nap window**: last wake plus the wake window for her age (50 min at 0–4 weeks, up to
  105 min after 3 months), ending at six months. Older children use their logged sleep
  routine rather than a newborn wake-window estimate.
- **Trends** tab: 14-day charts for bottle volume and feed count, sleep with the longest
  stretch, wet/dirty diapers and food entries; 7-day averages; growth entries. **Report for the
  pediatrician** opens a one-page PDF with the questions for the visit, the week, growth, visits and notes, to read and then share.
- **Questions for the pediatrician**: switch on "For the next visit" on any note. They are first in the
  report, under the next visit in the Guide (Visits & vaccines), and on Today on the day of a visit in the log; a tap
  marks one as answered, with room for what the doctor said. Both parents see the same list.
- **History** (Calendar → magnifier): every entry, searchable, filtered by feeds, diapers, sleep, health or notes, grouped by day; the month title jumps to any of the last 24 months.
- **Nursing timer**: tap Nurse, pick the side (it suggests the one she didn't finish on), switch sides or stop from Today; the split is saved on the entry.
- **Milestones**: in the Guide, tap a milestone when she does it; it's logged with the date
  and shows up on the timeline and in the report.
- **Emergencies** (top of the Guide at every age): when to call 911, Poison Control or her
  pediatrician, in the American Academy of Pediatrics' terms, with the numbers to tap, then
  a list of what can have happened, each a tap from its lines. The signs of illness in a newborn come first until she is a month old. Every
  line in `Emergencies.swift` names the AAP page it came from and quotes it; read that page
  before changing one. The words are for the US. `HelpRegion.swift` is the one place that
  turns them into "emergency services" and "your local poison center" on a phone set to
  another region, where no button rings a US number (911 stays in Canada).
- **Learning & play** (Guide): for each checkup age from 2 months to 3 years, ways to help,
  what most children do by then, and short research notes. Each note says what was found,
  how sure it is and what to try, and links its sources.

## Growing with her

Age-specific Guide content covers birth to the third birthday, with calendar-based
stages for 6–8, 9–11, 12–17, 18–23, 24–29 and 30–35 months. The guide links to CDC,
AAP and AASM sources. Visits & vaccines includes the 30-month and 3-year visits.
Correcting her birthday updates the stage and care reminder dates without changing
entries, milestone dates or sharing.

Food is available under Today → Medicine, temperature, food and more. Log meals,
snacks and common allergens; food entries have their own Today total, Trends chart,
weekly digest count and report rows. Milk feeds stay separate. Use notes for toilet
learning, routines and questions for visits.

Automatic milk, feed-gap and diaper targets end at six months. Sleep guidance
continues until the third birthday; custom targets stay saved until you change them.
Growth logging continues, with WHO girls' percentiles only through 24 months.
All logging, family features, search and export remain available at later ages.
Calendar arrows can reach older months beyond the 24-month quick-jump menu.

## Nanit (off in App Store builds)

Set `FeatureFlags.nanit = true` in `Mina/App/Preferences.swift` to show it. Settings → Connect Nanit: email and password, the code Nanit emails, then pick the
camera. The sign-in token is kept in the Keychain, the camera and the ids of the events read in the app's settings; the password nowhere. A build with the flag off deletes them at launch. Sleep and wake events from the
camera's message feed become sleep entries logged as "Nanit", synced when the app
comes to the foreground and by background app refresh roughly every 30 minutes.

This uses Nanit's private API (the same one the Home Assistant community bridge
uses): `POST /login` with `nanit-api-version: 1`, `POST /tokens/refresh`,
`GET /babies`, `GET /babies/{uid}/messages`. Nanit's sleep/wake message types
aren't documented, so `NanitEventMapper` matches type names containing
sleep/wake, and Settings lists every type the account has actually sent. If
sleep entries don't appear after a nap, read that list and tighten the mapping
in `Mina/Nanit/NanitSync.swift`. It can stop working whenever Nanit changes their
backend.

## Siri

The app's name is the trigger, and "my baby", "the baby" and "our baby" work as
alternates, so it reads naturally whatever the child is called. Replies use the
baby's real name. With more than one baby, phrases log to the one picked in Settings;
say "log a bottle for Olivia in Mina" to name another. Until one is picked, Siri logs
nothing and says so. A phrase needs the app's name in it: without "in Mina", Siri
doesn't know it is meant for the app.

Phrases:

- "Hey Siri, Mina ate 4 ounces" (also 120 milliliters, and half-ounce steps 1–10)
- "Mina nursed on the left"
- "Mina just peed" / "Mina just pooped" (a wet and dirty diaper goes in from Today)
- "I pumped 4 ounces for Mina"
- "Mina is asleep" / "Mina woke up"
- "Mina weighs 7 pounds 4 ounces" (any ounce from 5 lb to 15 lb 15 oz), or
  "Mina weighs 4.25 kilos" ("4 kilos 250" and "4250 grams" too; every 50 g from
  2.3 to 7.2 kg). Anything in between or beyond goes in under more → growth
- "When did Mina last eat?" / "When did Mina last poop?" / "How is Mina doing today?" /
  "How did Mina sleep yesterday?" These are answered on a locked phone, too
- "Undo the last entry in Mina"

Tummy time has no phrase of its own, because Apple allows an app ten and Mina
uses all ten. In Shortcuts, make a shortcut from Mina's **Log tummy time**
action and call it "Tummy time": "Hey Siri, tummy time" then asks how many
minutes it was.

Phrases live in `Mina/Intents/Intents.swift`. Spoken amounts are an enum so
Siri can match them without launching the app.

An entry found in the phone's own search (iOS 18 and later) opens in Mina when it
is tapped. With twins that doesn't change which of them is picked.

## Security

See [docs/SECURITY.md](docs/SECURITY.md) for the threat model and the decisions behind it: no server, iCloud private database with explicit sharing, data protection on the store, Nanit token in a non-syncing Keychain item, privacy manifests, and what a locked phone still shows and says.

## Release

CI checks the store metadata and builds and inspects an unsigned Release archive on every PR.
On the release Mac, run `scripts/release.py --export-only` to export the signed build.
Once the CloudKit Production schema is deployed and verified, run `scripts/release.py --schema-deployed` to upload.
Try the TestFlight build with [docs/two-phones.md](docs/two-phones.md): 20 minutes with two phones and a watch, what would hurt most first.
Run `scripts/check-archive.sh` on the `.xcarchive` it writes under `~/Library/Developer/Xcode/Archives/Mina/`.
Run `python3 scripts/asc-fill.py`, `python3 scripts/asc-prepare.py`, then `python3 scripts/asc-stage-review.py`.
The staging script never submits for review.
Signing and upload credentials live in `~/.config/ios-release.json`; see the top of `scripts/release.py`.

## Layout

- `Mina/Data` — Core Data model (built in code), the CloudKit-mirrored stack,
  `Logbook` (every write), `DaySummary`, sharing and sync monitors.
- `Mina/Intents` — App Intents and the App Shortcuts phrases.
- `Mina/Features` — a folder for each screen (Today, Calendar, History, Trends, Ask,
  Settings, Onboarding, Backups, Visit), and the feed alarm and the timers.
- `Mina/Guide` — stage-by-stage expectations (`Guidance.swift`), milestones, play ideas and
  research notes (`Development.swift`), when to call 911 or Poison Control
  (`Emergencies.swift`), and the Guide tab.
- `MinaWidgets`, `MinaWatch` — the widgets, controls and Live Activities; the watch app.
- `MinaTests`, `MinaUITests` — a new test goes in a file about its topic.
- `docs` — the website, the privacy policy, [SECURITY.md](docs/SECURITY.md), the checks on
  [two phones](docs/two-phones.md) and the App Store texts.
- `scripts` — tests without a simulator, the checks CI runs, the icon and releasing.
