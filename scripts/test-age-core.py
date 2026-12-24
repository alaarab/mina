#!/usr/bin/env python3
"""Run the tests that need only Foundation, on macOS or Linux, without an iOS SDK.

The app's own sources compile as they are, apart from their Apple framework
imports: foundation-shims.swift stands in for the few names those would supply.
Where a file mixes logic with a screen or a store, only the named declarations
are taken from it. Tests are the same ones the simulator runs.

To cover more, add to the lists below. A failure to compile here usually means a
listed file has started using something the shims lack: add it there, or drop the
file if it has stopped being plain logic.

Preferences get a throwaway suite, never the App Group, so a run cannot change a
family's settings.
"""
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile

SOURCES = [
    'Mina/App/Preferences.swift',
    'Mina/Data/DayGrouping.swift',
    'Mina/Data/Goals.swift',
    'Mina/Data/GrowthStandards.swift',
    'Mina/Data/MinaModel.swift',
    'Mina/Data/Prediction.swift',
    'Mina/Data/Quiet.swift',
    'Mina/Data/Shifts.swift',
    'Mina/Data/Summary.swift',
    'Mina/Design/Accessibility.swift',
    'Mina/Features/Ask/AskContext.swift',
    'Mina/Features/Ask/AskSafety.swift',
    'Mina/Guide/Guidance.swift',
]
# Logic that shares a file with a view, a store or a notification.
DECLARATIONS = {
    'Mina/Data/Logbook.swift': ['struct EntryDraft', 'final class Throttle', 'final class SerialTasks'],
    'Mina/Design/NightMode.swift': ['enum NightMode'],
    'Mina/Features/Calendar/CalendarView.swift': ['enum MonthGrid'],
    'Mina/Features/Trends/TrendsView.swift': ['struct DayStat', 'enum TrendMath'],
}
# Parts of an otherwise plain type that post notifications or fetch.
WITHOUT = {
    'Mina/Data/CareSchedule.swift': ['static func isDone(', 'static func scheduleReminders('],
    'Mina/Data/WeeklyDigest.swift': ['static func schedule('],
}
TESTS = [
    'MinaTests/AgeCoreTests.swift',
    'MinaTests/AskTests.swift',
    'MinaTests/LogMathTests.swift',
]
TEST_CLASSES = {
    'MinaTests/MinaTests.swift': [
        'CalendarTests', 'CoalescingTests', 'GoalsTests', 'GuidanceTests', 'MeasureTests', 'PredictorTests',
        'QuietTests', 'SpokenFormatTests', 'WeeklyDigestTests',
    ],
}

repo = Path(__file__).resolve().parent.parent


def span(text, signature, path):
    """Where a declaration starts and ends, from its signature to the matching brace."""
    match = re.search(rf'^[ \t]*{re.escape(signature)}', text, re.MULTILINE)
    if not match:
        sys.exit(f'{path}: no "{signature}"; update the lists in scripts/test-age-core.py')
    depth = 0
    for index in range(text.index('{', match.end()), len(text)):
        depth += {'{': 1, '}': -1}.get(text[index], 0)
        if depth == 0:
            return match.start(), index + 1
    sys.exit(f'{path}: "{signature}" never closes')


def pick(path, signatures):
    text = (repo / path).read_text()
    return '\n\n'.join(text[slice(*span(text, signature, path))] for signature in signatures) + '\n'


def drop(path, signatures):
    text = (repo / path).read_text()
    for signature in signatures:
        start, end = span(text, signature, path)
        text = text[:start] + text[end:]
    return text


def plain(text):
    """Swap framework imports for Foundation, and managed properties for stored ones."""
    text = re.sub(r'^import \w+\n', '', text, flags=re.MULTILINE)
    text = re.sub(r'^@objc\(\w+\)\n', '', text, flags=re.MULTILINE)
    text = re.sub(r'@NSManaged (public var \w+: Double)$', r'\1 = 0', text, flags=re.MULTILINE)
    return 'import Foundation\n' + text.replace('@NSManaged ', '')


def write_package(root):
    source, tests = root / 'Sources/Mina', root / 'Tests/MinaTests'
    source.mkdir(parents=True)
    tests.mkdir(parents=True)
    (root / 'Package.swift').write_text('''// swift-tools-version: 5.9
import PackageDescription
let package = Package(name: "MinaCore", platforms: [.macOS(.v13)], products: [], targets: [
    .target(name: "Mina"),
    .testTarget(name: "MinaTests", dependencies: ["Mina"])
])
''')
    app = {path: (repo / path).read_text() for path in SOURCES}
    app |= {path: pick(path, names) for path, names in DECLARATIONS.items()}
    app |= {path: drop(path, names) for path, names in WITHOUT.items()}

    group = '"group.com.alaarab.mina"'
    preferences = 'Mina/App/Preferences.swift'
    if app[preferences].count(group) != 1:
        sys.exit(f'{preferences}: expected the App Group name once; tests must not write to it')
    app[preferences] = app[preferences].replace(group, f'"mina-core-tests.{root.name}"')

    for path, text in app.items():
        (source / Path(path).name).write_text(plain(text))
    (source / 'Shims.swift').write_text((repo / 'scripts/foundation-shims.swift').read_text())

    for path in TESTS:
        (tests / Path(path).name).write_text((repo / path).read_text())
    for path, names in TEST_CLASSES.items():
        classes = pick(path, [f'final class {name}: XCTestCase' for name in names])
        (tests / Path(path).name).write_text('import Foundation\nimport XCTest\n@testable import Mina\n\n' + classes)


with tempfile.TemporaryDirectory(prefix='mina-age-core-') as directory:
    root = Path(directory)
    write_package(root)
    env = {**os.environ, 'CLANG_MODULE_CACHE_PATH': str(root / 'module-cache')}
    raise SystemExit(subprocess.run(['swift', 'test', '--package-path', str(root), '--jobs', '1', '--disable-sandbox', '--cache-path', str(root / 'cache'), '--config-path', str(root / 'config'), '--security-path', str(root / 'security'), '--manifest-cache', 'local'], env=env).returncode)
