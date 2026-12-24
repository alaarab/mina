#!/usr/bin/env python3
"""Run the tests of Mina's logic and its log on macOS or Linux, without an iOS SDK.

The app's own sources compile as they are, apart from their Apple framework
imports: foundation-shims.swift stands in for the few names those would supply,
and coredata-standin.swift for the store. Where a file mixes logic with a screen
or a notification, only the named declarations are taken from it. Tests are the
same ones the simulator runs, which stay the last word on anything Core Data.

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
    'Mina/App/LogUnits.swift',
    'Mina/App/Preferences.swift',
    'Mina/Data/Backup.swift',
    'Mina/Data/ControlState.swift',
    'Mina/Data/DayGrouping.swift',
    'Mina/Data/DayStats.swift',
    'Mina/Data/Goals.swift',
    'Mina/Data/GrowthStandards.swift',
    'Mina/Data/Logbook.swift',
    'Mina/Data/MinaModel.swift',
    'Mina/Data/Prediction.swift',
    'Mina/Data/Quiet.swift',
    'Mina/Data/ShiftChanges.swift',
    'Mina/Data/Shifts.swift',
    'Mina/Data/Summary.swift',
    'Mina/Data/WatchTap.swift',
    'Mina/Design/Accessibility.swift',
    'Mina/Features/Alarm/FeedAlarmPlan.swift',
    'Mina/Features/Ask/AskContext.swift',
    'Mina/Features/Ask/AskDevelopment.swift',
    'Mina/Features/Ask/AskSafety.swift',
    'Mina/Features/History/HistorySearch.swift',
    'Mina/Features/Timers/CareTimerPolicy.swift',
    'Mina/Features/Today/EntryInput.swift',
    'Mina/Features/Today/TodayLog.swift',
    'Mina/Features/Trends/ReportContent.swift',
    'Mina/Guide/Development.swift',
    'Mina/Guide/Guidance.swift',
]
# Logic that shares a file with a view, a store or a notification.
DECLARATIONS = {
    'Mina/App/MinaApp.swift': ['struct MergeOffer'],
    'Mina/Data/WatchBridge.swift': ['private extension Logbook'],
    'Mina/Design/NightMode.swift': ['enum NightMode'],
    'Mina/Features/Alarm/ShiftAlarmNotice.swift': ['enum ShiftAlarmGap'],
    'Mina/Features/Calendar/CalendarView.swift': ['enum MonthGrid'],
    'Mina/Features/Today/Undo.swift': ['struct UndoOffer', 'enum UndoRefusal', 'struct DeletedEntry', 'struct LoggedEntry', 'struct StoppedTimers', 'extension Logbook'],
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
    ('Mina/Data/WatchBridge.swift', 'WatchBridge'): ['func perform('],
    ('Mina/Features/Alarm/FeedAlarm.swift', 'FeedAlarm'): [
        'static let onKey', 'static let gapKey', 'static var isOn', 'static var gapMinutes', 'static func fireDate('],
    ('Mina/Features/Alarm/FeedAlerts.swift', 'FeedAlerts'): ['struct Outlook', 'static func outlook('],
    ('Mina/Intents/Intents.swift', 'LogNursingIntent'): ['static func record('],
    ('Mina/Intents/Intents.swift', 'NursingSide'): ['var spoken'],
    ('Mina/Intents/Intents.swift', 'UndoLastEntryIntent'): ['static func lastLoggedBabyID('],
    ('Mina/Nanit/NanitSync.swift', 'NanitSync'): ['nonisolated static let source'],
}
# Parts of an otherwise plain file that post notifications, or need a real store.
WITHOUT = {
    'Mina/Data/CareSchedule.swift': ['static func scheduleReminders('],
    'Mina/Data/WeeklyDigest.swift': ['static func schedule('],
    'MinaTests/AgePersistenceTests.swift': ['private func stack(', 'func testCorrectedBirthdayAndFamilyHistorySurviveSQLiteReopen('],
    'MinaTests/CareTimerPolicyTests.swift': ['func testEndEditDeleteAndRemoteMergeRemoveTimer('],
}
TESTS = [
    'MinaTests/AgeCoreTests.swift',
    'MinaTests/AgePersistenceTests.swift',
    'MinaTests/AskDevelopmentTests.swift',
    'MinaTests/AskTests.swift',
    'MinaTests/BackupImportTests.swift',
    'MinaTests/CSVExportTests.swift',
    'MinaTests/CareTimerPolicyTests.swift',
    'MinaTests/DailyAverageTests.swift',
    'MinaTests/DayFindingTests.swift',
    'MinaTests/DevelopmentTests.swift',
    'MinaTests/DigestForEveryBabyTests.swift',
    'MinaTests/DirtyDiaperGoalTests.swift',
    'MinaTests/EntryInputTests.swift',
    'MinaTests/FailedSaveTests.swift',
    'MinaTests/FeedAlarmPlanTests.swift',
    'MinaTests/FeedAlertsTests.swift',
    'MinaTests/FirstDayGoalsTests.swift',
    'MinaTests/FirstUnitsTests.swift',
    'MinaTests/GrowthPercentileTests.swift',
    'MinaTests/HistorySearchTests.swift',
    'MinaTests/LogMathTests.swift',
    'MinaTests/MeasureRoundingTests.swift',
    'MinaTests/MergeOfferTests.swift',
    'MinaTests/MergeTests.swift',
    'MinaTests/MilkGoalCapTests.swift',
    'MinaTests/OpenTimerTitleTests.swift',
    'MinaTests/OpenTimerTotalsTests.swift',
    'MinaTests/PartnerAlertTextTests.swift',
    'MinaTests/PredictionGapTests.swift',
    'MinaTests/QuietResumeTests.swift',
    'MinaTests/ReportContentTests.swift',
    'MinaTests/RunningTimerTests.swift',
    'MinaTests/ShiftOwnerTests.swift',
    'MinaTests/SiriLoggingTests.swift',
    'MinaTests/SleepTotalsTests.swift',
    'MinaTests/SpentPredictionTests.swift',
    'MinaTests/StashBalanceTests.swift',
    'MinaTests/TodayLogTests.swift',
    'MinaTests/UndoTests.swift',
    'MinaTests/WatchBridgeTests.swift',
    'MinaTests/WatchTapLoggingTests.swift',
    'MinaTests/WatchTapTests.swift',
    'MinaTests/WetDiaperGuidanceTests.swift',
    'MinaTests/WidgetSleepButtonTests.swift',
    'MinaTests/WidgetTimelineTests.swift',
]
TEST_CLASSES = {
    'MinaTests/MinaTests.swift': [
        'BabyChoiceTests', 'BackupTests', 'BulkWriteTests', 'CalendarTests', 'CoalescingTests',
        'ControlStateTests', 'DayGroupingTests', 'GoalsTests', 'GuidanceTests', 'LogbookTests', 'MeasureTests',
        'MultipleBabiesTests', 'NanitTests', 'NursingTimerTests', 'PartnerAlertBatchingTests', 'PartnerAlertTests',
        'PredictorTests', 'QuietTests', 'ShiftTests', 'SpokenFormatTests', 'SpokenTests', 'WeeklyDigestTests',
    ],
}

repo = Path(__file__).resolve().parent.parent


def span(text, signature, path):
    """Where a declaration starts and ends: to the matching brace, or a constant's one line."""
    match = re.search(rf'^[ \t]*{re.escape(signature)}', text, re.MULTILINE)
    if not match:
        sys.exit(f'{path}: no "{signature}"; update the lists in scripts/test-age-core.py')
    if ' let ' in signature:
        return match.start(), text.index('\n', match.end())
    depth = 0
    for index in range(text.index('{', match.end()), len(text)):
        depth += {'{': 1, '}': -1}.get(text[index], 0)
        if depth == 0:
            return match.start(), index + 1
    sys.exit(f'{path}: "{signature}" never closes')


def pick(path, signatures):
    text = (repo / path).read_text()
    return '\n\n'.join(text[slice(*span(text, signature, path))] for signature in signatures) + '\n'


def extend(path, name, signatures):
    return f'extension {name} {{\n{pick(path, signatures)}}}\n'


def drop(path, signatures):
    text = (repo / path).read_text()
    for signature in signatures:
        start, end = span(text, signature, path)
        text = text[:start] + text[end:]
    return text


def plain(text):
    """Swap framework imports for Foundation, and managed properties for the stand-in's."""
    text = re.sub(r'^import (?!XCTest)\w+\n', '', text, flags=re.MULTILINE)
    text = re.sub(r'^@objc\(\w+\)\n', '', text, flags=re.MULTILINE)
    text = re.sub(r'@NSManaged (public var (\w+): \S+)', r'\1 { get { managed("\2") } set { setManaged("\2", newValue) } }', text)
    return 'import Foundation\n' + text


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
    for (path, name), names in MEMBERS.items():
        app[path] = app.get(path, '') + extend(path, name, names)
    app |= {path: drop(path, names) for path, names in WITHOUT.items() if path not in TESTS}

    group = '"group.com.alaarab.mina"'
    preferences = 'Mina/App/Preferences.swift'
    if app[preferences].count(group) != 1:
        sys.exit(f'{preferences}: expected the App Group name once; tests must not write to it')
    app[preferences] = app[preferences].replace(group, f'"mina-core-tests.{root.name}"')

    for path, text in app.items():
        (source / Path(path).name).write_text(plain(text))
    for name in ['foundation-shims.swift', 'coredata-standin.swift']:
        (source / name).write_text((repo / 'scripts' / name).read_text())
    # Foundation has its own of these; the tests mean the stand-in's.
    (tests / 'Names.swift').write_text('@testable import Mina\n' + ''.join(
        f'typealias {name} = Mina.{name}\n' for name in ['NSManagedObjectContext', 'NSPredicate']))

    for path in TESTS:
        (tests / Path(path).name).write_text(plain(drop(path, WITHOUT.get(path, []))))
    for path, names in TEST_CLASSES.items():
        classes = pick(path, [f'final class {name}: XCTestCase' for name in names])
        (tests / Path(path).name).write_text('import Foundation\nimport XCTest\n@testable import Mina\n\n' + classes)


elsewhere = sorted({f'MinaTests/{path.name}' for path in (repo / 'MinaTests').glob('*.swift')} - {*TESTS, *TEST_CLASSES})
print('Test files left to the simulator:', ', '.join(elsewhere) or 'nothing', flush=True)

with tempfile.TemporaryDirectory(prefix='mina-age-core-') as directory:
    root = Path(directory)
    write_package(root)
    env = {**os.environ, 'CLANG_MODULE_CACHE_PATH': str(root / 'module-cache')}
    raise SystemExit(subprocess.run(['swift', 'test', '--package-path', str(root), '--jobs', '1', '--disable-sandbox', '--cache-path', str(root / 'cache'), '--config-path', str(root / 'config'), '--security-path', str(root / 'security'), '--manifest-cache', 'local'], env=env).returncode)
