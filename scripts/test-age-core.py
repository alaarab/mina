#!/usr/bin/env python3
"""Run the tests of Mina's logic and its log on macOS or Linux, without an iOS SDK.

The app's own sources compile as they are, apart from their Apple framework
imports: foundation-shims.swift stands in for the few names those would supply,
and coredata-standin.swift for the store. Tests are the same ones the simulator
runs, which stay the last word on anything Core Data.

Files are found, not listed:
- every test in MinaTests runs, except those in SIMULATOR_ONLY, each with why;
- every app file that imports nothing but Foundation and Core Data is compiled.

Where a file mixes logic with a screen or a notification, only the declarations
named below are taken from it. A test that needs one that isn't named fails the
run, which then says where the app declares it. So does a test that was found
and didn't run: this never passes by running less.

Preferences get a throwaway suite, never the App Group, so a run cannot change a
family's settings.
"""
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile

# Compiled whole although they import more: the shims have the few names they use.
ALSO_PLAIN = [
    'Mina/App/Preferences.swift', 'Mina/Data/Logbook.swift', 'Mina/Data/MinaModel.swift', 'Mina/Data/Reminders.swift',
    'Mina/Intents/BabyWeight.swift', 'Mina/Intents/FeedAmount.swift',
]
# Logic that shares a file with a view, a store or a notification.
DECLARATIONS = {
    'Mina/App/MinaApp.swift': ['struct MergeOffer'],
    'Mina/Data/WatchBridge.swift': ['@MainActor\nfinal class WatchBridge', 'private extension Logbook'],
    'Mina/Design/NightMode.swift': ['enum NightMode'],
    'Mina/Features/Alarm/ShiftAlarmNotice.swift': ['enum ShiftAlarmGap'],
    'Mina/Features/Calendar/CalendarView.swift': ['enum MonthGrid'],
    'Mina/Features/History/HistoryView.swift': ['enum HistoryFilter'],
    'Mina/Features/Settings/SettingsView.swift': ['extension Shifts'],
    'Mina/Features/Today/ExtraSheets.swift': ['enum MedicineName'],
    'Mina/Features/Today/Undo.swift': ['struct UndoOffer', 'enum UndoRefusal', 'struct DeletedEntry', 'struct LoggedEntry', 'struct StoppedTimers', 'extension Logbook'],
    'Mina/Intents/Entities.swift': ['enum RelativeDay', 'struct DaySummaryEntity', 'struct DaySummaryQuery'],
    'Mina/Nanit/NanitClient.swift': ['struct NanitMessage', 'extension NanitMessage'],
    'Mina/Nanit/NanitSync.swift': ['struct NanitSleepEvent', 'enum NanitEventMapper'],
}
# Plain members of a type that is otherwise all framework; the shims declare the type.
MEMBERS = {
    ('Mina/Data/PartnerAlerts.swift', 'PartnerAlerts'): [
        'static let alertWindow', 'static let bodyLimit', 'static let maxAlertsPerHour', 'private static let postedKey',
        'static func isRecent(', 'static func alertsPostedRecently(', 'static func recordAlertPosted(',
        'struct Message', 'static func message(', 'static func summary(', 'private static func list(', 'static func clip('],
    ('Mina/Data/PersistenceController.swift', 'PersistenceController'): ['func isShared(', 'func preferredBaby('],
    ('Mina/Features/Alarm/FeedAlarm.swift', 'FeedAlarm'): [
        'static let onKey', 'static let gapKey', 'static var isOn', 'static var gapMinutes', 'static func fireDate(',
        'static var pendingDismissal', 'static func unansweredDismissal('],
    ('Mina/Features/Alarm/FeedAlerts.swift', 'FeedAlerts'): ['struct Outlook', 'static func outlooks(', 'static func outlook(', 'static func oneLogEach('],
    ('Mina/Intents/Intents.swift', 'EndSleepIntent'): ['static func wake('],
    ('Mina/Intents/Intents.swift', 'LogNursingIntent'): ['static func record('],
    ('Mina/Intents/Intents.swift', 'NursingSide'): ['var spoken'],
    ('Mina/Intents/Intents.swift', 'UndoLastEntryIntent'): ['static func lastLoggedBabyID('],
    ('Mina/Nanit/NanitSync.swift', 'NanitSync'): ['nonisolated static let source'],
}
# Parts of an otherwise plain file that post notifications, or need the app running.
WITHOUT = {
    'Mina/Data/AutoBackup.swift': ['static func start(', 'private static func saveAll('],
    'Mina/Data/CareSchedule.swift': ['static func scheduleReminders('],
    'Mina/Data/WeeklyDigest.swift': ['static func schedule('],
}
# Whole files of tests, or some of what is in one, that ask for more than the
# stand-ins have, and what that is.
SIMULATOR_ONLY = {
    'MinaTests/AgePersistenceTests.swift': {
        'private func stack(': 'opens a store file',
        'func testCorrectedBirthdayAndFamilyHistorySurviveSQLiteReopen(': 'opens a store file',
    },
    'MinaTests/AppLifecycleTests.swift': 'asks UIKit which callbacks Mina answers',
    'MinaTests/AutoBackupTests.swift': {
        'func testARestoredEntryHasItsPictureOrSaysItWasLost(': 'puts a picture back',
    },
    'MinaTests/CareTimerPolicyTests.swift': {
        'func testEndEditDeleteAndRemoteMergeRemoveTimer(': 'merges one context into another',
    },
    'MinaTests/MinaTests.swift': {
        'final class ChangelogTests: XCTestCase': 'reads CHANGELOG.md from the app',
        'final class PhotoTests: XCTestCase': 'draws and strips pictures',
    },
    'MinaTests/PhotoUndoOnDiskTests.swift': 'opens a store file',
    'MinaTests/StoreRetryTests.swift': 'opens a store file',
}

repo = Path(__file__).resolve().parent.parent
SCRIPT = 'scripts/test-age-core.py'


def read(path):
    if not (repo / path).exists():
        sys.exit(f'{path}: gone, but still named in {SCRIPT}')
    return (repo / path).read_text()


def swift(folder):
    return {str(path.relative_to(repo)): path.read_text() for path in sorted((repo / folder).rglob('*.swift'))}


def span(text, signature, path):
    """Where a declaration starts and ends: to the matching brace, or a constant's one line."""
    match = re.search(rf'^[ \t]*{re.escape(signature)}', text, re.MULTILINE)
    if not match:
        sys.exit(f'{path}: no "{signature}"; update the lists in {SCRIPT}')
    if ' let ' in signature:
        return match.start(), text.index('\n', match.end())
    depth = 0
    for index in range(text.index('{', match.end()), len(text)):
        depth += {'{': 1, '}': -1}.get(text[index], 0)
        if depth == 0:
            return match.start(), index + 1
    sys.exit(f'{path}: "{signature}" never closes')


def located(text, path, line=1):
    """So that errors and failed tests name the file in the repository, and its line."""
    return f'#sourceLocation(file: "{repo / path}", line: {line})\n{text}\n'


def pick(path, signatures):
    text = read(path)
    spans = [span(text, signature, path) for signature in signatures]
    return '\n'.join(located(text[start:end], path, text.count('\n', 0, start) + 1) for start, end in spans)


def extend(path, name, signatures):
    return f'extension {name} {{\n{pick(path, signatures)}}}\n'


def drop(text, path, signatures):
    """Leaves out declarations, and keeps the lines after them where they were."""
    for signature in signatures:
        start, end = span(text, signature, path)
        text = text[:start] + '\n' * text.count('\n', start, end) + text[end:]
    return text


def plain(text):
    """Leave framework imports out, and swap managed properties for the stand-in's."""
    text = re.sub(r'^(?:@\w+ )?import (?!XCTest|Mina)\w+$', '', text, flags=re.MULTILINE)
    text = re.sub(r'^@objc\(\w+\)$', '', text, flags=re.MULTILINE)
    text = re.sub(r'@NSManaged (public var (\w+): \S+)', r'\1 { get { managed("\2") } set { setManaged("\2", newValue) } }', text)
    return 'import Foundation\n' + text


def app_sources():
    imports = {path: set(re.findall(r'^(?:@\w+ )?import (\w+)', text, re.MULTILINE)) for path, text in swift('Mina').items()}
    whole = {path for path, names in imports.items() if names <= {'Foundation', 'CoreData'}} | {*ALSO_PLAIN, *WITHOUT}
    for path in [*DECLARATIONS, *(path for path, _ in MEMBERS)]:
        if path in whole:
            sys.exit(f'{path} is compiled whole, so take it out of DECLARATIONS or MEMBERS in {SCRIPT}')
    sources = {path: located(drop(read(path), path, WITHOUT.get(path, [])), path) for path in sorted(whole)}
    sources |= {path: pick(path, names) for path, names in DECLARATIONS.items()}
    for (path, name), names in MEMBERS.items():
        sources[path] = sources.get(path, '') + extend(path, name, names)
    return sources


def test_sources():
    """Every test file, without what only a simulator can run."""
    tests = swift('MinaTests')
    for path, reason in SIMULATOR_ONLY.items():
        text = read(path)
        if isinstance(reason, str):
            del tests[path]
        else:
            tests[path] = drop(text, path, reason)
    return {path: located(text, path) for path, text in tests.items()}


def test_names(sources):
    names = set()
    for text in sources.values():
        parts = re.split(r'^(?:@\w+ )*(?:final )?class (\w+)\s*:\s*XCTestCase\b', text, flags=re.MULTILINE)
        for name, body in zip(parts[1::2], parts[2::2]):
            names |= {f'{name}.{test}' for test in re.findall(r'^\s+(?:@?\w+ )*func (test\w*)\(\)', body, re.MULTILINE)}
    return names


def write_package(root, app, tests):
    source, target = root / 'Sources/Mina', root / 'Tests/MinaTests'
    source.mkdir(parents=True)
    target.mkdir(parents=True)
    (root / 'Package.swift').write_text("""// swift-tools-version: 5.9
import PackageDescription
let package = Package(name: "MinaCore", platforms: [.macOS(.v13)], products: [], targets: [
    .target(name: "Mina"),
    .testTarget(name: "MinaTests", dependencies: ["Mina"])
])
""")
    group = '"group.com.alaarab.mina"'
    preferences = 'Mina/App/Preferences.swift'
    if app[preferences].count(group) != 1:
        sys.exit(f'{preferences}: expected the App Group name once; tests must not write to it')
    app[preferences] = app[preferences].replace(group, f'"mina-core-tests.{root.name}"')

    for path, text in app.items():
        (source / path.replace('/', '.')).write_text(plain(text))   # a name of its own, or Swift warns about each `located`
    for name in ['foundation-shims.swift', 'coredata-standin.swift']:
        (source / name).write_text(read(f'scripts/{name}'))
    # Foundation has its own of these; the tests mean the stand-in's.
    (target / 'Names.swift').write_text('@testable import Mina\n' + ''.join(
        f'typealias {name} = Mina.{name}\n' for name in ['NSManagedObjectContext', 'NSPredicate']))
    for path, text in tests.items():
        (target / path.replace('/', '.')).write_text(plain(text))


def run(root, *arguments):
    """Passes the output on as it comes, and returns it with the exit code."""
    env = {**os.environ, 'CLANG_MODULE_CACHE_PATH': str(root / 'module-cache')}
    command = ['swift', *arguments, '--package-path', str(root), '--jobs', '1', '--disable-sandbox', '--cache-path', str(root / 'cache'),
               '--config-path', str(root / 'config'), '--security-path', str(root / 'security'), '--manifest-cache', 'local']
    output = []
    with subprocess.Popen(command, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors='replace') as process:
        for line in process.stdout:
            print(line, end='', flush=True)
            output.append(line)
    return process.returncode, ''.join(output)


def explain(log, app):
    """What a build that failed is missing, and where that is."""
    print(f'\nThis did not compile off a Mac, so no test ran. If the app builds, {SCRIPT} has to catch up:')
    everywhere, shims = swift('Mina') | swift('MinaTests'), swift('scripts')
    found = dict.fromkeys(re.findall(r'^(\S+\.swift):(\d+):\d+: error: (.*)$', log, re.MULTILINE))
    named = {}
    for path, line, message in found:
        path = path.removeprefix(f'{repo}/')
        lacks = re.search(r"cannot find (?:type )?'(?P<name>\w+)' in scope|type '(?P<owner>\w+)[^']*' has no member '(?P<member>\w+)'", message)
        name = lacks and (lacks['name'] or lacks['member'])
        if (path, name) in named or not name and any(other == path for other, _ in named):
            continue   # said already, or most likely follows from what was
        named[path, name] = True
        print(f'- {path}:{line}: {message}')
        if not name:
            continue
        # Top-level, or a member: anything deeper is somebody's local variable.
        declaration = re.compile(rf'^(?:    )?(?:[@\w()]+ )*(?:struct|class|enum|actor|protocol|typealias|func|var|let|case) {name}\b', re.MULTILINE)
        declared = [other for other, text in everywhere.items()
                    if declaration.search(text) and re.search(rf'\b(?:struct|class|enum|actor|protocol|extension) {lacks["owner"] or ""}', text)]
        for other in declared:
            if other in SIMULATOR_ONLY:
                print(f'  {name} is in {other}, some or all of which is under SIMULATOR_ONLY.')
            elif other in WITHOUT:
                print(f'  {name} is in {other}, which leaves out what is named under WITHOUT.')
            elif other not in app or other in DECLARATIONS or any(other == path for path, _ in MEMBERS):
                print(f'  {name} is in {other}. Name it under DECLARATIONS or MEMBERS.')
        if not declared:
            print(f"  {name} isn't Mina's. If it is Apple's, {' or '.join(shims)} can stand in for it.")
    print('A test that needs a simulator goes under SIMULATOR_ONLY, with the reason.')


def main():
    app, tests = app_sources(), test_sources()
    expected = test_names(tests)
    left = {f'{path}{f": {name.rstrip("(")}" if name else ""}': reason for path, reasons in SIMULATOR_ONLY.items()
            for name, reason in (reasons.items() if isinstance(reasons, dict) else [('', reasons)])}
    with tempfile.TemporaryDirectory(prefix='mina-age-core-') as directory:
        root = Path(directory)
        write_package(root, app, tests)
        code, log = run(root, 'build', '--build-tests')
        if code:
            explain(log, app)
            return code
        code, log = run(root, 'test', '--skip-build')
    # "LogTests.testOne" on Linux, "-[MinaTests.LogTests testOne]" on a Mac.
    begun, ran = ({f'{name}.{test}' for name, test in re.findall(rf"Test Case '(?:-\[\w+\.)?(\w+)[. ](\w+)\]?' (?:{how})", log)}
                  for how in ('started', 'passed|failed|skipped'))
    print('\nLeft to the simulator:')
    for name, reason in left.items():
        print(f'- {name} ({reason})')
    if stopped := begun - ran:
        print(f'\n{", ".join(stopped)} brought the run down; the reason is above. {len(expected - begun)} tests never got their turn.')
        return code or 1
    if missing := expected - ran:
        print(f'\nThese are in MinaTests and did not run: {", ".join(sorted(missing))}')
        return code or 1
    print(f'\n{len(ran)} tests ran here.' + (' Some failed; see above.' if code else ''))
    return code


if __name__ == '__main__':
    sys.exit(main())
