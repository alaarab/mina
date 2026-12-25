# From a merge to the App Store

For the owner, who does this about once a year. About three hours of your own, with two
phones, a watch and the release Mac; then Apple's review. Words in **bold** are on a page
of Apple's. As of November 2026 Mina has only ever been on TestFlight, so the first time
through has steps that never come back: they are marked *first time*.

**Nothing below happens by itself.** A merge into `main` tests Mina and publishes the
website and the privacy policy (all of `docs/`). It uploads no app.

## What can't be undone

- **A field in iCloud's Production** stays for good. More can be added, none renamed or removed.
- **A build number, and a version number once it was in the store,** can't be used again.
- **A version parents have.** There is no way back to the last one, only a newer one through
  review. Taking Mina off sale leaves it on their phones. What it wrote in their logs stays.

Until you press **Submit for Review**, all the rest can be changed.

## 1. Before the merge

1. In `project.yml` raise `MARKETING_VERSION`, and head the newest part of `CHANGELOG.md`
   with the same number. `python3 scripts/check-release.py` says if they differ.
2. Read `docs/store/listing.md` and `docs/privacy.html` as a parent would. Do they still fit?
3. Look at TestFlight: a build stops opening 90 days after its upload. If a family uses
   one that is about to end, a new build is urgent and the store can wait.
4. All checks on the pull request are green. Merge.

## 2. iCloud: does Production have every field?

TestFlight and the store use Production only, and it learns nothing by itself. If one field
is missing, nothing syncs any more, not just that field. All a parent sees is a line that
begins "Problem", at Sharing in Mina's settings. So look before you upload.

1. Open [CloudKit Console](https://icloud.developer.apple.com) → **CloudKit Database** →
   `iCloud.com.alaarab.mina`. Choose **Production**, then **Record Types**.
2. Compare with this list, one by one, and then with **Development**:
   - `CD_Baby`: `CD_id`, `CD_name`, `CD_birthDate`, `CD_onDutyDeviceID`, `CD_onDutyName`,
     `CD_onDutySince`, `CD_shiftsJSON`
   - `CD_LogEntry`: `CD_id`, `CD_kindRaw`, `CD_startedAt`, `CD_endedAt`, `CD_amountML`,
     `CD_sideRaw`, `CD_diaperRaw`, `CD_note`, `CD_loggedBy`, `CD_createdAt`, `CD_deviceID`,
     `CD_weightGrams`, `CD_lengthCM`, `CD_headCM`, `CD_temperatureC`, `CD_label`,
     `CD_photo`, `CD_photoThumb`, `CD_baby`
   - Core Data's own, in both: `CD_entityName`, and for texts and pictures a second field
     ending in `_ckAsset`. Whatever Development has of these, Production must have.
3. **All there?** Go on to part 3. **Missing in Production only?** **Deploy Schema
   Changes**, read what it is going to add, **Deploy**. Then look at Production again: the
   sheet has been known to say that nothing is new when something was.
4. **Missing in Development too?** Run Mina from Xcode in a simulator signed in to iCloud,
   log an entry that has it (a note with a photo; a shift), wait a minute, and look again.
   Not on your own phone: that build would take the place of the real one.

A quick sign that it is done already: on two phones with a **TestFlight** build, a note with
a photo, a weight and a shift all reach the other phone. A build from Xcode proves nothing
here, it uses Development.

## 3. Build and upload, on the release Mac

Needs Xcode 26 or later, `xcodegen`, `python3 -m pip install -r requirements.txt`, and
`~/.config/ios-release.json` (the top of `scripts/release.py` says what is in it). The
script builds the folder as it is, so first `git switch main && git pull`, and see that
`git status` has nothing to say.

1. `scripts/release.py --export-only` tests, signs and uploads nothing. If it doesn't know
   the simulator, add `--test-destination "platform=iOS Simulator,name=…"`. On a new Mac it
   counts builds from 1: add `--build-number` with one more than TestFlight's highest.
2. `scripts/check-archive.sh` with the path of the `.xcarchive` it wrote, in
   `~/Library/Developer/Xcode/Archives/Mina/`. It must end without an error.
3. `scripts/release.py --schema-deployed`, with the same additions, uploads. The switch is
   your word that part 2 is done; nothing checks it. "The Core Data model changed" means
   that the file did, perhaps only a comment. Part 2 is the answer to that too.
4. After 10 to 30 minutes the build is in TestFlight.

## 4. Try it

[Two phones and a watch](two-phones.md), all of it, with this build. A step that says "don't
release" means it. Then fix, merge, and start again at part 3.

## 5. App Store Connect, by hand

At [appstoreconnect.apple.com](https://appstoreconnect.apple.com), in this order:

1. **Business**: no agreement waits for you, and *first time* say whether you are a trader
   (the EU's Digital Services Act). Without it Mina isn't sold there.
2. The version. *First time* it is there already, begun as 1.0: give it the number in
   `project.yml`. Later: **+** beside iOS App.
3. The texts. *First time* `python3 scripts/asc-fill.py`, then
   `python3 scripts/asc-prepare.py --contact-phone "+…" --public-distribution` (free, in every
   country). Later copy them from `docs/store/listing.md` and `CHANGELOG.md` yourself:
   `asc-fill.py` was written for the record of that first version, and no other.
4. **Age Rating**, after the script, which answers "None" to everything and doesn't know the
   questions Apple added in 2026. Read what Apple means by [medical or treatment information](https://developer.apple.com/help/app-store-connect/reference/app-information/age-ratings-values-and-definitions/)
   beside Mina's pages on medicine and emergencies, and answer it yourself.
5. **App Privacy**: no data collected, then **Publish**. *First time*, and if that ever changes.
6. **App Compliance** → [Regulated Medical Device](https://developer.apple.com/help/app-store-connect/manage-app-information/declare-regulated-medical-device-status/):
   *first time*. Every app in Health & Fitness has to answer.
7. **Screenshots** for iPhone, iPad 13-inch and Apple Watch, without transparency.
8. **Build** → **+** → the one you tried in part 4, not just the newest.
9. **App Store Version Release**: the script sets automatic, live as soon as Apple approves.
   Choose **Manually release** if you want to be awake for it.

`python3 scripts/asc-audit.py` then shows what is filled in, and changes nothing.

## 6. Send it

**Add for Review** (or `python3 scripts/asc-stage-review.py`), read it all once more,
**Submit for Review**. No script does that. Until it is out you can still take it out of
review; then the wait starts over. If Apple asks something, answer there. It only takes a
new build if they want something changed.

If you chose manual: **Release This Version** once it is approved. It can take a day to
show everywhere. Then update your own two phones from the store, see that a feed still
reaches the other one.
