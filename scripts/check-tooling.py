#!/usr/bin/env python3
"""Check Python syntax, exercise dependency-backed tools without credentials, keep
Today and the rows of a log from asking the store on every redraw, every goal on all of her
weights, and every text that says where something is in Mina right."""
import ast
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import time

import jwt
from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric import ec
from PIL import Image


repo = Path(__file__).resolve().parent.parent
scripts = sorted(repo.rglob("*.py"))
scripts = [p for p in scripts if not any(part.startswith(".") for part in p.relative_to(repo).parts)]
for path in scripts:
    ast.parse(path.read_text(), filename=str(path))
print(f"Python syntax: {len(scripts)} scripts pass")

# Execute the real icon generator in a scratch repo so checked-in artwork is untouched.
with tempfile.TemporaryDirectory(prefix="mina-tooling-") as directory:
    root = Path(directory)
    script = root / "scripts" / "make-appicon.py"
    script.parent.mkdir()
    exec(compile((repo / "scripts/make-appicon.py").read_text(), str(script), "exec"), {"__file__": str(script)})
    with Image.open(root / "Mina/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png") as icon:
        icon.load()
        assert icon.size == (1024, 1024) and icon.mode == "RGB"
        assert icon.getpixel((0, 0)) == (0xE4, 0x82, 0x6F)
        assert icon.getpixel((470, 700)) == (0xFF, 0xF4, 0xE6)
print("Pillow icon generation: valid image, sky and moon pixels pass")

# Compile only ASC's actual token function; module initialization reads owner credentials.
module = ast.parse((repo / "scripts/asc.py").read_text())
token = next(node for node in module.body if isinstance(node, ast.FunctionDef) and node.name == "token")
key = ec.generate_private_key(ec.SECP256R1())
namespace = {
    "jwt": jwt, "time": time,
    "cfg": {"issuer_id": "offline-test", "key_id": "ephemeral"},
    "KEY": key.private_bytes(serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8, serialization.NoEncryption()),
}
exec(compile(ast.Module(body=[token], type_ignores=[]), "asc-token", "exec"), namespace)
encoded = namespace["token"]()
claims = jwt.decode(encoded, key.public_key(), algorithms=["ES256"], audience="appstoreconnect-v1", issuer="offline-test")
assert claims["exp"] - claims["iat"] == 1100
assert jwt.get_unverified_header(encoded)["kid"] == "ephemeral"
print("ASC token: actual ES256 signing, verification and claims pass")

# The Debug app compiles the widgets' views for `-open widgets`. The release app leaves
# out each of those files, and no file of its own by the same name.
target = re.search(r"^  Mina:\n(.*?)^  \w", (repo / "project.yml").read_text(), re.M | re.S).group(1)
shown = set(re.findall(r"path: MinaWidgets/(\S+\.swift)", target)) - {"WidgetIntents.swift"}
excluded = re.search(r"^        Release:\n          EXCLUDED_SOURCE_FILE_NAMES: \[(.*)\]$", target, re.M)
assert excluded and set(excluded.group(1).split(", ")) == shown, f"project.yml: the release app has to leave out exactly {sorted(shown)}"
assert not shown & {path.name for path in (repo / "Mina").rglob("*.swift")}, "the release app would lose a file of its own"
print(f"Release app: {len(shown)} widget files left out")

# What ends the simulator tests when the simulator has died, and only then.
def watched(seconds, code):
    run = subprocess.run([sys.executable, str(repo / "scripts/watch-output.py"), seconds, sys.executable, "-uc", code], capture_output=True, text=True, timeout=60)
    return run.returncode, run.stdout.splitlines()[:1]
assert watched("20", "print('a'); raise SystemExit(65)") == (65, ["a"]), "a test that fails"
assert watched("3", "import time\nfor _ in range(8): print('a'); time.sleep(0.5)") == (0, ["a"]), "slow, and says so"
assert watched("3", "import time; print('a'); time.sleep(50)") == (75, ["a"]), "silent"
print("Watched output: stops what has gone silent, and nothing else")

# The pictures of the watch: of the smallest, and never a run that waits or fails for them.
with tempfile.TemporaryDirectory(prefix="mina-watch-") as directory:
    root = Path(directory)
    (root / "xcrun").write_text(f"""#!{sys.executable}
import json, os, sys, time
simctl, command, *rest = sys.argv[1:]
if command == "list":
    watch = lambda name: {{"name": f"Apple Watch {{name}}", "udid": name, "isAvailable": True}}
    print(json.dumps({{"devices": {{"x.iOS-26-5": [watch("no")], "x.watchOS-9-4": [watch("(40mm)")], "x.watchOS-26-5": [watch("(46mm)"), watch("(42mm)")]}}}}))
elif command == "bootstatus" and (os.environ["WATCH"] == "never" or rest[0] != "(42mm)"): time.sleep(60)
elif command == "launch" and os.environ["WATCH"] == "broken": sys.exit(4)
elif command == "io": open(rest[-1], "w").close()
""")
    (root / "xcrun").chmod(0o755)
    def pictures(how, seconds):
        environment = dict(os.environ, PATH=f"{root}:{os.environ['PATH']}", WATCH=how)
        run = subprocess.run([sys.executable, str(repo / "scripts/watch-pictures.py"), "Watch.app", str(root / how), seconds], env=environment, capture_output=True, text=True, timeout=30)
        return run.returncode, len(list((root / how).iterdir()))
    status, taken = pictures("works", "9")
    assert status == 0 and 0 < taken < 14, "those there was time for"
    assert pictures("never", "1") == (0, 0), "a simulator that doesn't start"
    assert pictures("broken", "9") == (0, 0), "an app that doesn't start"
print("Watch pictures: as many as there is time for, and no more waiting than that")

# A question to the log reads every entry a child has, so what Today draws goes
# through TodayFacts, which keeps the answers. Only what a tap does, and a sheet
# as it opens, may ask for itself.
may_ask = ("try ", "lookups.facts(", "goals(setFor:", "StoppedTimers(", "case .bottle: BottleSheet(")
today = (repo / "Mina/Features/Today/TodayView.swift").read_text().splitlines()
asks = [f"{number}: {line.strip()}" for number, line in enumerate(today, 1)
        if re.search(r"in: context|context\.(fetch|count)", line) and not any(allowed in line for allowed in may_ask)]
assert any("lookups.facts(" in line for line in today) and not asks, "TodayView.swift asks the store while it draws; see TodayFacts:\n" + "\n".join(asks)
print("Today: draws from facts it keeps, not from the store")

# So do the rows of an entry and the fields of a weight, wherever they are shown.
# Handed the entry alone, they had asked four times over for each weight drawn.
drawn = [f"{name}: {line.strip()}" for name in ("Today/EntryRow", "Today/WeightAdvice", "../Design/Accessibility", "History/HistoryView", "Calendar/CalendarView", "Trends/TrendsView")
         for line in (repo / f"Mina/Features/{name}.swift").read_text().splitlines()
         if re.search(r"Logbook\.shared|managedObjectContext(?!\))|\.fetch\(|in: context", line) and "lookups.facts(" not in line]
once = {"Logbook.swift", "TodayFacts.swift", "SettingsView.swift", "Intents.swift", "MinaWidgets.swift"}
drawn += [f"{path.name}: {line.strip()}" for folder in ("Mina", "MinaWidgets") for path in (repo / folder).rglob("*.swift") if path.name not in once
          for line in path.read_text().splitlines() if re.search(r"\.(latest|birth)Weight\(for:", line)]
assert not drawn, "looked up for every row or key that is drawn; see TodayFacts:\n" + "\n".join(drawn)
print("Rows and weight fields: say what their screen knows")

# The widgets' and Siri's goals are in code no test runs, and it compiles without
# the birth weight: a newborn who lost some would get less milk, and sleep longer.
goals = [(path, line.strip()) for folder in ("Mina", "MinaWidgets") for path in (repo / folder).rglob("*.swift")
         for line in path.read_text().splitlines() if "weighedAt: weight?.at" in line]
without = [f"{path.name}: {line}" for path, line in goals if "birth: weight?.birth" not in line]
assert len(goals) >= 4 and not without, "goals that leave out what she was born with:\n" + "\n".join(without)
print(f"Goals: all {len(goals)} go by her birth weight, too")

# Once an action has a sentence, Shortcuts shows what is in it or listed after it,
# and nothing else: with twins, a choice that isn't there can't be made.
actions = [part for name in ("Intents", "Entities") for part in re.split(r"\n(?=struct )", (repo / f"Mina/Intents/{name}.swift").read_text())
           if "var baby: BabyEntity?" in part and "parameterSummary" in part]
hidden = [part.split(":")[0].split()[-1] for part in actions if not re.search(r"parameterSummary.*\\\.\$baby", part)]
assert len(actions) >= 7 and not hidden, "Shortcuts can't choose the baby in: " + ", ".join(hidden)
print(f"Shortcuts: all {len(actions)} actions with a sentence let her parents choose the baby")

# A text that sends a parent to a place in Mina names one that is there: "Settings →
# Automatic backups", "in Settings, under Sharing", "tap “Manage sharing”", "Tap Sleep on Today".
def strings(code, at=0, inside=False):
    """Every string in Swift code, with … for what is filled in, and the strings in there."""
    found, depth = [], 0
    while at < len(code):
        if code.startswith("//", at) and not inside:
            at = code.find("\n", at) % (len(code) + 1)
        elif code.startswith('#"', at):
            at = code.index('"#', at + 2) + 2
        elif code[at] == '"':
            close, text = '"""' if code.startswith('"""', at) else '"', ""
            at += len(close)
            while not code.startswith(close, at):
                if code.startswith("\\(", at):
                    more, at = strings(code, at + 2, inside=True)
                    found, text = found + more, text + "…"
                elif code[at] == "\\":
                    text, at = text + {"n": "\n", '"': '"'}.get(code[at + 1], ""), at + 2
                else:
                    text, at = text + code[at], at + 1
            found, at = found + [text], at + len(close)
        else:
            depth += {"(": 1, ")": -1}.get(code[at], 0)
            at += 1
            if inside and depth < 0:
                break
    return (found, at) if inside else found

swift = {path: strings(path.read_text()) for folder in ("Mina", "MinaWidgets", "MinaWatch") for path in sorted((repo / folder).rglob("*.swift"))}
def names(where=""):
    """What stands on the screens there, a row also without what it has in brackets."""
    return {name for path, texts in swift.items() if where in str(path) for text in texts for name in (text, text.split(" (")[0])}
# A section with its rows, from "var sharingSection: some View" to the next one.
sections = [strings(part) for part in re.split(r"\n    private var (?=\w+Section: some View)", (repo / "Mina/Features/Settings/SettingsView.swift").read_text())[1:]]
rows, anywhere, guide, today = {name for part in sections for text in part for name in (text, text.split(" (")[0])}, names(), names("/Mina/Guide/"), names("/Mina/Features/Today/")
apples = ("Apple Account", "Face ID & Passcode", "Allow Access When Locked", "Remove Me")  # places and buttons of iOS

def missing(text):
    """The places this text names that aren't there."""
    def check(pattern, known):
        for match in re.finditer(pattern, text):
            rest = text[match.end():].lstrip("“")
            if rest[:1].isupper() and not any(rest.startswith(name) and not rest[len(name):][:1].isalnum() for name in {*known, *apples} if name):
                yield " ".join(text[match.start():match.end() + 40].split())
    return [*check(r"Settings → ", rows), *check(r"Settings →[^.;:]*? → ", anywhere), *check(r"Settings(?:, | and, |[^.;]{0,30}, )under ", rows), *check(r"Guide, under ", guide),
            *check(r"\bunder (?=[“A-Z])", anywhere | {"Settings"}), *check(r"\b(?:[Tt]ap|[Pp]ick|[Cc]hoose|[Cc]hange|[Ss]et|[Uu]nder|[Oo]pen) (?=“)", anywhere),
            *check(r"\b[Tt]ap (?=[A-Z][\w ]* on Today)", today)]

said = [(path.name, text) for path, texts in swift.items() for text in texts]
for path in (repo / "README.md", *sorted((repo / "docs").glob("*.md")), *sorted((repo / "docs").glob("*.html"))):
    said += [(path.name, " ".join(re.sub(r"<[^>]+>|\*\*|`", "", part).split()).replace("&amp;", "&")) for part in re.split(r"\n\s*\n|</(?:p|li|h\d)>", path.read_text())]
places = [text for _, text in said if re.search(r"Settings →|under [“A-Z]|[Tt]ap “", text)]
lost = sorted({f"{name}: {place}" for name, text in said for place in missing(text)})
# "Words in **bold** are on the screen", says the checklist for two phones. Its steps are numbered.
checklist = " ".join((repo / "docs/two-phones.md").read_text().split())
bold = {word.rstrip(".") for words in re.findall(r"\*\*(.+?)\*\*", checklist) if not re.match(r"\d\. ", words)
        for word in words.split(" → ")} - {"A", "B", "bold", "Share JSON backup"}  # the last is a button of 1.1.1
screens = [re.compile(".+".join(map(re.escape, " ".join(text.split()).split("…")))) for text in anywhere if len(text.replace("…", "")) > 5]
written = " ".join(" ".join(text.split()) for text in anywhere)
unseen = sorted(word for word in bold if word not in written and not any(screen.match(word + " 1:00") for screen in screens))
assert len(bold) > 20 and not unseen, "two-phones.md says that these are on the screen: " + ", ".join(unseen)

assert not missing("Settings → Backups of the log, or under Baby in Settings → Baby → Add another baby. Tap Sleep on Today."), "what is there"
assert all(map(missing, ("Settings → Sirens.", "Settings → Baby → Sirens.", "Pick her in Settings, under Sirens.", "Tap “Send sirens”.", "Tap Sirens on Today."))), "what isn't"
assert len(places) > 30 and not lost, "no such place in Mina:\n" + "\n".join(lost)
print(f"Places: all {len(places)} texts that send a parent somewhere name a place that is there, and the checklist's {len(bold)} words are on a screen")
