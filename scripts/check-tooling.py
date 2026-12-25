#!/usr/bin/env python3
"""Check Python syntax, exercise dependency-backed tools without credentials, keep
Today and the rows of a log from asking the store on every redraw, and every goal on all of her weights."""
import ast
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

# What ends the simulator tests when the simulator has died, and only then.
def watched(seconds, code):
    run = subprocess.run([sys.executable, str(repo / "scripts/watch-output.py"), seconds, sys.executable, "-uc", code], capture_output=True, text=True, timeout=60)
    return run.returncode, run.stdout.splitlines()[:1]
assert watched("20", "print('a'); raise SystemExit(65)") == (65, ["a"]), "a test that fails"
assert watched("3", "import time\nfor _ in range(8): print('a'); time.sleep(0.5)") == (0, ["a"]), "slow, and says so"
assert watched("3", "import time; print('a'); time.sleep(50)") == (75, ["a"]), "silent"
print("Watched output: stops what has gone silent, and nothing else")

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
