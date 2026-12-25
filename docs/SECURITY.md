# Security

Mina is a newborn log for two phones. There is no Mina server, no account and no
analytics. This page says where the data actually lives, who can read it, and
what an attacker gets in the three cases worth worrying about.

## What is stored, and where

| Data | Where it lives |
| --- | --- |
| Entries, baby name and birthday | `Mina.sqlite` / `Mina-shared.sqlite` in the App Group container `group.com.alaarab.mina`, and in the user's own iCloud (CloudKit container `iCloud.com.alaarab.mina`). Mina doesn't leave these files or its settings out of the iPhone's own backups, so iCloud Backup or a backup on a computer has them, too |
| Photos on notes and milestones | The same stores (the full picture as an external file next to the SQLite, the thumbnail in the row) and the same private or shared CloudKit database, where the full picture is a `CKAsset` |
| Settings: units, your name, partner alerts on/off, device id, last bottle, each child's daily goals and whether the feed alarm is for her, the ids of the children removed on this phone, shifts from a backup until they are used again, iCloud's names for the people on a share, the names of the logs shared with this phone, when a shared log first came to this phone, when anybody last had a shift, when this phone was last quiet or off duty and when that was told, this phone's time zone and the one before it, and ids and times that keep the alarm, the alerts and the timers in order | `UserDefaults` in the same App Group, and the device id once more in a file there |
| What the Apple Watch app shows: the baby's name and id, the last feed, when a sleep began, last bottle size and unit, whether this phone may only view the log, and whether a tap on the watch wasn't saved because of that | The latest snapshot, passed phone to watch by WatchConnectivity. The watch keeps no log of its own; a tap made out of reach waits there until the phone is near |
| Search index, iOS 18 and later: the last 300 entries' titles (for a note, its text), times and photo thumbnails, and her name if there is more than one baby | The phone's own Spotlight index, which takes in or out what a change is about, and once a day all of it |
| Automatic backups: a daily copy of the entries and the shifts (names, times, the phones' ids and a time zone) for about five weeks, and one copy of each picture. Only of this parent's own log, never of one shared with this phone | `Backups` in the app's own Application Support folder, on this phone only: `NSFileProtectionComplete`, left out of iPhone backups, never sent anywhere. A deleted entry or picture stays in them for some weeks. The copies of a log that is no longer on the phone, such as one merged into the partner's or removed in Settings, stay until deleted. Settings can delete them all at once |
| A file made for sharing: the export (JSON), the spreadsheet (CSV) and the pediatrician's report (PDF, made whenever Trends is opened) | The app's temporary folder, until the next one of the same name or until iOS empties it. It goes where the parent sends it, and nowhere by itself |
| Questions to Ask and its answers | Memory only, gone when the sheet closes |
| Nanit sign-in token, if a camera is connected | Keychain, service `com.alaarab.mina.nanit` |
| The connected Nanit camera: its name and id, which baby it is for, when it was connected and last read, the ids of the events read and the kinds seen | `UserDefaults` in the App Group |
| Nanit password | Nowhere. It is held in memory on the link sheet only for the two calls the login needs, then cleared |

The App Group is what lets the widgets read and write the same log as the app.
It is also why the store is not inside the app's own sandbox directory.

## Who can read it

- **Both parents**, through CloudKit sharing. The owner creates a `CKShare` on
  the baby record; the share sheet is private-only (`.allowPrivate` is in every
  `availablePermissions`, and the share's `publicPermission` is never set), so
  there is no public "anyone with the link" mode and the invitee must be a
  specific Apple Account. Either parent can see the other's entries, names and
  notes. That is the point of the app.
- **Whoever else a parent invites**, a grandparent or a sitter: to make changes,
  as the other parent, or to view only. Who can only view sees all of it too.
- **Apple**, to the extent that iCloud holds the records. Mina uses the private
  and shared CloudKit databases, not the public one.
- **Nanit**, for the account the user connects: the sign-in, and requests for the
  account's babies and the camera's event list. Nothing from the log.
- **Nobody else.** Nothing is sent to the developer or to any third party.

Settings shows a participant's email or phone number only when iCloud has no
name for them yet, only on the owner's phone, and only the address the owner
typed into the share sheet in the first place. The invitee never sees it.

## Threats

**Someone has the unlocked phone.** They have the log, the same as if they had
the app. Mina has no passcode of its own, and adding one would be theatre next
to the phone's own.

**Someone has the phone, locked.** The store files and the App Group directory
are `NSFileProtectionCompleteUntilFirstUserAuthentication`, so a phone that has
not been unlocked since it booted holds them encrypted with keys that are not in
memory. After the first unlock the files are readable to anything running as the
app, which is the price of CloudKit importing the partner's entries in the
background and widgets refreshing on the lock screen. One small file can be read
even before that: a copy of the device id, a random UUID that says nothing about
anyone, so that a widget drawn too early doesn't give the phone a new one. The
Nanit token is
`kSecAttrAccessibleAfterFirstUnlock` for the same reason, and
`kSecAttrSynchronizable = false` so it never rides iCloud Keychain to another
device.

A locked phone still shows some of the log. The Last feed widget on the Lock Screen
says when she ate or how long she has been asleep, and the day's totals, to whoever
picks the phone up. It is marked `.privacySensitive()`, but that only lets a parent
decide: iOS hides it once Lock Screen widgets are turned off in iOS Settings → Face ID &
Passcode → Allow Access When Locked, and shows it until then. A button on a widget does
nothing until the phone is unlocked, which is iOS's rule. Notifications obey the usual
"show previews when unlocked" setting; what they say is under "Decisions worth knowing".

Siri answers there too, on purpose. "When did Mina last eat?" is answered aloud
on a locked phone, to whoever asks: the last feed or meal, whether she is nursing now
and which side is next, the last poop, today's feeds, milk, diapers, sleep and goals,
or yesterday's totals. Logging by
voice, and undoing this phone's last entry within 15 minutes, work there too.
Asking hands-free in the dark is what Siri is for here, so Mina doesn't ask for
Face ID first. What a parent typed is not read out: undo says "the note", not
what was in it. The shortcut action "Get recent entries" does return notes, to
shortcuts the parent builds. A parent who doesn't want this can turn off Siri
for the locked phone in iOS Settings.

Control Center works there as well, for a parent who has put Mina's controls there
or on the Lock Screen. Whoever holds the locked phone can log with them: the usual
bottle, a wet diaper, and nursing and sleep, which they can also end. What is
finished they can't change or delete, and what they log stands in the log under
this phone's name, for a parent to delete. They see whether nursing or a sleep is
on; amounts, times and sides are `.privacySensitive()`, which hides them in a control
while the phone is locked. To stop it, take the
control away again, or turn off Control Center in iOS Settings → Face ID & Passcode
→ Allow Access When Locked.

The nursing and sleep timers go on the Lock Screen only when a parent turns that
on. Don't count on their words and times being hidden, marked as they are. The buttons
never are: "Switch side" and "Woke up" tell that she is nursing or asleep. A tap on one asks for
Face ID or the passcode first, which is iOS's rule. They are turned off in Mina under
Settings → Display.

**Someone has the iCloud account.** They have everything: the records, and the
ability to add themselves to the share. iCloud is the trust boundary; Mina
cannot be stronger than the Apple Account behind it. Two-factor authentication
on that account is the real control here.

**Someone is on the network.** CloudKit traffic is Apple's, over TLS. The only
other traffic is Nanit: HTTPS to `api.nanit.com`, with a redirect to any other
address not followed, TLS 1.2 minimum, App Transport
Security left at its defaults with no exception domains, and no custom trust
evaluation anywhere in the app. The Nanit session is an ephemeral `URLSession`
with no cookie jar, no credential store and no on-disk cache, so nothing about
the session is written outside the Keychain. Requests time out at 20 seconds.

## Decisions worth knowing

- Ask runs on Apple's on-device model. Each question hands it her name, age and
  two weeks of the log, notes included, the latest temperatures, medicine,
  growth, visits and milestones from before that, the goals her parents set, and the
  earlier questions and answers of that chat. Mina has no other model to fall back to,
  so a phone without Apple Intelligence gets the guide's own lines, looked up on
  the phone, rather than a server's answer. Dictation sets `requiresOnDeviceRecognition`
  and is refused on a phone that can't do that, and no audio is saved.
- Errors from Nanit are scrubbed before they reach the UI: any value under a key
  that looks secret, and any bare 20-character token-shaped run, becomes `***`.
  The raw reply body is never interpolated into an error message.
- Nanit's API is undocumented and unofficial. Every reply decodes leniently: a
  record that does not parse is skipped rather than failing the whole sync, and
  a shape Mina does not recognise is a soft error, never a crash.
- Disconnecting Nanit deletes the Keychain token (both the synchronisable and
  non-synchronisable forms, for items written by older builds), the camera, the
  processed message ids, the seen type list and the scheduled background
  refresh. A build with the feature off does the same at launch, for a camera
  connected in an earlier one.
- Photos are re-rendered before they are stored: at most 1600 px on the long
  side, written from a bare bitmap, so the GPS, Exif and TIFF blocks a camera
  embeds (where and when it was taken, on which phone) never reach the store or
  the partner's phone. They live in the private or shared CloudKit database like
  every other entry and never leave iCloud; a partner alert says "added a photo"
  and carries no image; Spotlight gets the thumbnail only; widgets get nothing.
  Sharing a picture from the viewer is an explicit act that hands the stripped
  JPEG to the share sheet.
- Partner notifications carry the baby's name and the entry, by design: that is
  the feature. They use `interruptionLevel = .active`, so they never break
  through a Focus, and free note text is cut to 120 characters so a long private
  note cannot spill onto a lock screen in full.
- Both bundles ship a `PrivacyInfo.xcprivacy` declaring no tracking, no
  collected data types, and `UserDefaults` as a required-reason API, with
  reasons `1C8F.1` (App Group) and `CA92.1` (this target's own defaults, read
  once to migrate pre-App-Group settings). The watch app uses no such API and
  keeps nothing itself, so it has none. The app also declares free disk
  space, reason `E174.1`: automatic backups stop while the phone is nearly full,
  so the log can still be saved. The number is never stored or sent.

## Out of scope

- A jailbroken or malware-carrying phone. Mina relies on iOS sandboxing.
- A compromised Apple Account, as above.
- Anything Nanit does with the account on their side.
- Hiding the log from the other parent. Sharing is symmetric on purpose.
- Erasing everything from a partner's phone after unsharing. Revoking the share
  cuts iCloud access. iCloud should then take the log off their phone when it
  next syncs, with what they logged in it, but Mina can't check that it did. A
  phone that stays offline keeps its copy, and files they exported and pictures
  they saved are theirs to delete.

## Reporting

Mina is open source at <https://github.com/alaarab/mina>. Open an issue. There
is no server to take down and no user data for a maintainer to leak, so please
report through the repository rather than privately.

## Who's on, alarms and pushes

"Who's on" is stored on the shared baby record (a device id, a display name and a
timestamp), and so are the shifts (names, times, device ids, and the time zone of the phone
that last logged a feed, a diaper, a sleep or other care), so every participant sees
them; the device id is a random UUID with no
link to the person or the hardware. The feed alarm is scheduled locally through
AlarmKit and never writes to the log: its Stop button only records a dismissal
time on the phone. Partner alerts are built on the phone from entries that arrived through
iCloud's silent push; no notification text travels through Apple's push
service. Alerts are limited to recent entries, batched, and capped per hour, except for
a fever and a medicine that isn't a vitamin.
