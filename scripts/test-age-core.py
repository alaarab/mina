#!/usr/bin/env python3
"""Run the tests of Mina's logic and its log on macOS or Linux, without an iOS SDK.

The app's own sources compile as they are, apart from their Apple framework
imports: foundation-shims.swift stands in for the few names those would supply,
and coredata-standin.swift for the store. Tests are the same ones the simulator
runs, which stay the last word on anything Core Data.

Nothing has to be listed when code or a test is added. Every app file is taken.
What needs more of Apple's frameworks than the stand-ins have (a screen, the
camera) is left out, function by function, until the rest compiles. Every test
is taken too, except those in SIMULATOR_ONLY, each with why.

A test is never left out quietly. If one doesn't compile here, the others still
run, and then the run fails, saying what was missing and what the compiler said.
If any other test in MinaTests didn't run, it fails too: this can't pass by
running less.

Preferences get a throwaway suite, never the App Group, so a run cannot change a
family's settings.

--left-out shows what was left out of the app, and why, without running a test.
"""
import os
from pathlib import Path
import platform
import re
import shutil
import subprocess
import sys
import tempfile

# Whole files of tests, or some of what is in one, that ask for more than the
# stand-ins have, and what that is.
SIMULATOR_ONLY = {
    'MinaTests/AgePersistenceTests.swift': {
        'private func stack(': 'opens a store file',
        'func testCorrectedBirthdayAndFamilyHistorySurviveSQLiteReopen(': 'opens a store file',
    },
    'MinaTests/AppLifecycleTests.swift': 'asks the running app and UIKit',
    'MinaTests/LaunchTests.swift': {'func testNothingStartsUntilTheLogCanBeRead(': 'opens a store file'},
    'MinaTests/MergePhotoOnDiskTests.swift': 'opens a store file',
    'MinaTests/MinaTests.swift': {
        'final class ChangelogTests: XCTestCase': 'reads CHANGELOG.md from the app',
        'final class PhotoTests: XCTestCase': 'draws and strips pictures',
    },
    'MinaTests/OldAlertCleanupTests.swift': "needs CloudKit's own errors",
    'MinaTests/OldStoreMoveTests.swift': 'opens a store file',
    'MinaTests/OneLogClosedTests.swift': {'func testWithTheSharedFileClosed(': 'opens a store file'},
    'MinaTests/OwnLogClosedTests.swift': 'opens a store file',
    'MinaTests/PhotoUndoOnDiskTests.swift': 'opens a store file',
    'MinaTests/SharedLogOnDiskTests.swift': 'opens a store file',
    'MinaTests/StoreRetryTests.swift': 'opens a store file',
    'MinaTests/SyncTroubleTests.swift': {'func testTheNumbersAreCloudKitsOwn(': "compares with CloudKit's own"},
    'MinaTests/UpdateFrom111Tests.swift': {'func testAnswersAreStillReadAloud(': 'asks the voice'},
    'MinaTests/UpdateOnDiskTests.swift': 'opens a store file',
}

repo = Path(__file__).resolve().parent.parent
SCRIPT = 'scripts/test-age-core.py'
STAND_INS = ['scripts/foundation-shims.swift', 'scripts/coredata-standin.swift']
MACOS = '14.0'   # has what iOS 17 has
DECLARES = re.compile(r'\b(struct|class|enum|actor|protocol|extension|typealias|func|var|let|case|init)\b ?(\w+)?')
ERROR = re.compile(r'^(/.+?\.swift):(\d+):\d+: error: (.*)$', re.MULTILINE)
LACKS = re.compile(r"cannot find (?:type )?'(\w+)' in scope|type '(\w+)[^']*' has no member '(\w+)'")


class Part:
    """A declaration: a whole type or function, or one member of a type."""

    def __init__(self, source, first, last, inside=None):
        self.source, self.first, self.last, self.inside, self.why = source, first, last, inside, None
        while re.fullmatch(r'\s*@\w+(\(.*\))?', source.lines[first]) and first < last:
            first += 1
        while last > first and re.match(r'\s*(//|#|$)', source.lines[last]):
            last -= 1   # what follows is about the next one
        self.head, self.last = first, last
        self.text = source.lines[first].strip()
        match = DECLARES.search(re.sub(r'"[^"]*"', '', self.text))
        self.kind, self.name = match.groups() if match else ('', '')
        self.name = self.name or self.kind
        self.members = []
        if inside is None and last > first and self.text.endswith('{') and self.kind in ('struct', 'class', 'enum', 'actor', 'protocol', 'extension'):
            self.members = [Part(source, *lines, inside=self) for lines in source.starts(first + 1, last, 4)]

    @property
    def left_out(self):
        return self.why or self.inside and self.inside.why

    def leave_out(self, why):
        self.why = why
        for index in range(self.first, self.last + 1):
            if not re.match(r'\s*#(if|else|endif)', self.source.lines[index]):
                self.source.lines[index] = ''


class Source:
    """A Swift file of which parts can be left out. The lines keep their numbers."""

    def __init__(self, path):
        if not (repo / path).exists():
            sys.exit(f'{path}: gone, but still named in {SCRIPT}')
        self.path = path
        self.lines = (repo / path).read_text().split('\n')
        self.parts = [Part(self, *lines) for lines in self.starts(0, len(self.lines), 0)]

    def starts(self, first, end, indent):
        """First and last lines of what is declared at this indentation, with its attributes."""
        found, quoted, attribute = [], False, False
        for index in range(first, end):
            line, was_quoted = self.lines[index], quoted
            quoted ^= line.count('"""') % 2 == 1
            text = line[indent:]
            if was_quoted or line[:indent].strip() or not text or text[0] in ' \t}])' or re.match(r'//|#(if|else|endif)|(@\w+ )?import ', text):
                continue
            if not attribute:
                if found:
                    found[-1][1] = index - 1
                found.append([index, end - 1])
            attribute = bool(re.fullmatch(r'@\w+(\(.*\))?', text))
        return found

    def at(self, line):
        """The smallest part this line is in."""
        for part in self.parts:
            if part.first <= line <= part.last:
                return next((member for member in part.members if member.first <= line <= member.last), part)

    def everything(self):
        return [part for top in self.parts for part in (top, *top.members)]

    def swift(self):
        """Without framework imports, and with managed properties swapped for the stand-in's."""
        text = '\n'.join(self.lines)
        text = re.sub(r'^(?:@\w+ )?import (?!XCTest|Mina)\w+$', '', text, flags=re.MULTILINE)
        text = re.sub(r'^@objc\(\w+\)$', '', text, flags=re.MULTILINE)
        text = re.sub(r'@NSManaged (public var (\w+): \S+)', r'\1 { get { managed("\2") } set { setManaged("\2", newValue) } }', text)
        text = re.sub(r'canImport\((\w+)\)', lambda match: 'true' if match[1] == 'WatchConnectivity' else 'false', text)
        # Linux has no way to set these, and no test goes on the network.
        text = re.sub(r'^ *\w+\.(waitsForConnectivity|tlsMinimumSupportedProtocolVersion) = \S+$', '', text, flags=re.MULTILINE)
        # Errors and failed tests name the file in the repository, and its line.
        return ('import Foundation\n#if canImport(FoundationNetworking)\nimport FoundationNetworking\n#endif\n'
                f'#sourceLocation(file: "{repo / self.path}", line: 1)\n{text}\n')

    def write(self, folder):
        # A name of its own, or Swift warns about each `#sourceLocation`.
        (folder / self.path.replace('/', '.')).write_text(self.swift())


# MARK: What is compiled

def app_sources(stand_ins):
    project = (repo / 'project.yml').read_text()
    target = re.search(r'^  Mina:\n(.*?)^  \w', project, re.MULTILINE | re.DOTALL)
    paths = [str(path.relative_to(repo)) for path in sorted((repo / 'Mina').rglob('*.swift'))]
    paths += re.findall(r'path: (\S+\.swift)', target[1])
    app = {path: Source(path) for path in paths}

    group, preferences = '"group.com.alaarab.mina"', app['Mina/App/Preferences.swift']
    named = [index for index, line in enumerate(preferences.lines) if group in line]
    if len(named) != 1:
        sys.exit(f'{preferences.path}: expected the App Group name once; tests must not write to it')
    preferences.lines[named[0]] = preferences.lines[named[0]].replace(group, 'throwawaySuite')

    # A type the stand-ins have too becomes an extension of theirs, with what they lack.
    ours = {part.name: part for source in stand_ins for part in source.parts if part.kind in ('struct', 'class', 'enum', 'protocol')}
    for source in app.values():
        for part in source.parts:
            if part.name in ours and part.kind != 'extension':
                replaced = {member.name for member in ours[part.name].members} | {member for member in re.findall(r'(?:func|var|let) (\w+)', ours[part.name].text)}
                source.lines[part.head] = f'extension {part.name} {{' + ('}' if part.text.endswith('}') else '')
                for member in part.members:
                    if member.name in replaced:
                        member.leave_out(f'{SCRIPT} has a stand-in for it')
    return app


def test_sources():
    """Every test file, without what only a simulator can run."""
    tests = {path: Source(path) for path in (str(path.relative_to(repo)) for path in sorted((repo / 'MinaTests').rglob('*.swift')))}
    for path, reasons in SIMULATOR_ONLY.items():
        source = tests.get(path) or Source(path)
        if isinstance(reasons, str):
            del tests[path]
            continue
        for signature, reason in reasons.items():
            part = next((part for part in source.everything() if part.text.startswith(signature)), None)
            if not part:
                sys.exit(f'{path}: no "{signature}"; update SIMULATOR_ONLY in {SCRIPT}')
            part.leave_out(reason)
    return tests


def names_for_tests(stand_ins, app, tests):
    """Swift that settles, in favour of the stand-ins, what they and Apple both have.

    On a Mac, XCTest brings Apple's frameworks along, so a test sees both and
    can't choose. What the tests' own module declares comes before either.
    """
    kinds = ('struct', 'class', 'enum', 'actor', 'protocol', 'typealias')
    theirs = {part.name for source in stand_ins for part in source.parts if part.kind in kinds}
    ours = theirs | {part.name for source in app.values() for part in source.parts if part.kind in kinds}
    # What they add to a type that is really Apple's, such as `Notification.Name`.
    added = ['\n'.join(source.lines[part.head:part.last + 1]) for source in stand_ins for part in source.parts if part.kind == 'extension' and part.name not in ours]
    used = set(re.findall(r'\w+', '\n'.join([*added, *('\n'.join(source.lines) for source in tests.values())])))
    return '\n'.join(['import Foundation', '@testable import Mina', *(f'typealias {name} = Mina.{name}' for name in sorted(theirs & used)), *added, ''])


def test_names(tests):
    names = set()
    for source in tests.values():
        parts = re.split(r'^(?:@\w+ )*(?:final )?class (\w+)\s*:\s*XCTestCase\b', '\n'.join(source.lines), flags=re.MULTILINE)
        for name, body in zip(parts[1::2], parts[2::2]):
            names |= {f'{name}.{test}' for test in re.findall(r'^\s+(?:@?\w+ )*func (test\w*)\(\)', body, re.MULTILINE)}
    return names


# MARK: Compiling and running

def run(root, command, show):
    """Its exit code and output, which it can also pass on as it comes."""
    env = {**os.environ, 'CLANG_MODULE_CACHE_PATH': str(root / 'module-cache')}
    output = []
    with subprocess.Popen(command, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors='replace') as process:
        for line in process.stdout:
            if show:
                print(line, end='', flush=True)
            output.append(line)
    return process.returncode, ''.join(output)


def package(root, *arguments, show=False):
    return run(root, ['swift', *arguments, '--package-path', str(root), '--jobs', '1', '--disable-sandbox', '--cache-path', str(root / 'cache'),
                      '--config-path', str(root / 'config'), '--security-path', str(root / 'security'), '--manifest-cache', 'local'], show)


def leave_out_errors(log, sources):
    """Leaves out the parts these errors are in, and returns the files that changed."""
    changed = {}
    for path, line, message in sorted({(path.removeprefix(f'{repo}/'), int(line), message) for path, line, message in ERROR.findall(log)}):
        part = path in sources and sources[path].at(line - 1)
        if part and not part.left_out:
            part.leave_out(f'{path}:{line}: {message}')
            changed[path] = sources[path]
    return changed.values()


def in_its_words(log, most=12):
    """The compiler's own messages, each once, with the code and the notes under it."""
    said, taking = {}, None
    for line in log.splitlines():
        if ERROR.match(line):
            taking = said.setdefault(line, []) if line not in said else None
        elif re.match(r'(/.+: (warning|remark): |\[\d+/\d+\]|error: )', line):
            taking = None
        elif taking is not None and line.strip() and len(taking) < 24:
            taking.append(line)
    blocks = ['\n'.join([line, *more]) for line, more in said.items()]
    rest = f'\n\nand {len(blocks) - most} more' if len(blocks) > most else ''
    return '\n\n'.join(blocks[:most]) + rest if blocks else '\n'.join(log.splitlines()[-60:])


def leave_out_the_rest(root, folder, app):
    """Leaves out of the app whatever doesn't type-check, and then what needed that."""
    swiftc = ['swiftc'] if shutil.which('swiftc') else ['swift', '--driver-mode=swiftc']
    target = ['-target', f'{platform.machine()}-apple-macosx{MACOS}'] if sys.platform == 'darwin' else []
    changed = app.values()
    while True:
        for source in changed:
            source.write(folder)
        code, log = run(root, [*swiftc, '-typecheck', '-whole-module-optimization', '-swift-version', '5', '-suppress-warnings', '-D', 'DEBUG', '-module-name', 'Mina', *target,
                               *map(str, sorted(folder.glob('*.swift')))], show=False)
        if code == 0:
            return
        changed = leave_out_errors(log, app)
        if not changed:
            sys.exit(f'This did not compile, and not because of code that can be left out:\n\n{in_its_words(log)}')
        print(f'Left out what {len(set(ERROR.findall(log)))} errors were in, across {len(changed)} files.', flush=True)


def build(root, folder, tests):
    """Builds everything, without the tests that don't compile. Returns what the compiler said about those."""
    trouble = ''
    while True:
        # All that is wrong in one go: a Mac to try again on can be hours away.
        code, log = package(root, 'build', '--build-tests', '-Xswiftc', '-continue-building-after-errors')
        if code == 0:
            return trouble
        changed = leave_out_errors(log, tests)
        if not changed:
            sys.exit(f'The tests did not build:\n\n{in_its_words(log)}')
        trouble += log
        for source in changed:
            source.write(folder)
        print(f'Left out tests that did not compile, in {", ".join(source.path for source in changed)}. This run will fail.', flush=True)


def explain(log, app):
    """What the tests that didn't compile are missing, and why that isn't there."""
    parts = {}
    for source in app.values():
        for part in source.everything():
            parts.setdefault(part.name, []).append(part)

    def cause(name, owner, seen=frozenset()):
        """What was missing first, when one thing left out took others with it."""
        found = [part for part in parts.get(name, []) if not owner or part.inside and part.inside.name == owner]
        if name in seen or not all(part.left_out for part in found):
            return None
        whys = [each.why for part in found for each in (*part.members, part, part.inside) if each and each.why]
        for why in whys:
            lacks = LACKS.search(why)
            deeper = lacks and cause(lacks[1] or lacks[3], lacks[2], seen | {name})
            if deeper:
                return deeper
        return next(iter(whys), None)

    causes = {}
    for path, line, message in dict.fromkeys(ERROR.findall(log)):
        lacks = LACKS.search(message)
        name = lacks and (lacks[1] or lacks[3])
        place = f'{path.removeprefix(f"{repo}/")}:{line}'
        causes.setdefault(name and cause(name, lacks[2]) or f'{place}: {message}', {}).setdefault(name, place)
    print(f'\nSome tests did not compile here. If the app builds, {" or ".join(STAND_INS)} has to catch up:')
    for why, names in causes.items():
        print(f'- {why}')
        if needed := [f'{name} ({place})' for name, place in names.items() if name and not why.startswith(place)]:
            print(f'  which left out what the tests need: {", ".join(needed)}')
    print(f'A test that needs a simulator goes under SIMULATOR_ONLY in {SCRIPT}, with the reason.')
    print(f'\nIn the compiler\'s words:\n\n{in_its_words(log)}')


def main():
    stand_ins = [Source(path) for path in STAND_INS]
    app, tests = app_sources(stand_ins), test_sources()
    expected = test_names(tests)
    with tempfile.TemporaryDirectory(prefix='mina-age-core-') as directory:
        root = Path(directory)
        code_folder, test_folder = root / 'Sources/Mina', root / 'Tests/MinaTests'
        code_folder.mkdir(parents=True)
        test_folder.mkdir(parents=True)
        (root / 'Package.swift').write_text(f"""// swift-tools-version: 5.9
import PackageDescription
let package = Package(name: "MinaCore", platforms: [.macOS("{MACOS}")], products: [], targets: [
    .target(name: "Mina"),
    .testTarget(name: "MinaTests", dependencies: ["Mina"])
])
""")
        for source in [*stand_ins, *tests.values()]:
            source.write(code_folder if source in stand_ins else test_folder)
        (code_folder / 'Suite.swift').write_text(f'let throwawaySuite = "mina-core-tests.{root.name}"\n')
        (test_folder / 'Names.swift').write_text(names_for_tests(stand_ins, app, tests))

        leave_out_the_rest(root, code_folder, app)
        if '--left-out' in sys.argv:
            for source in app.values():
                for part in source.everything():
                    if part.why:
                        print(f'{f"{part.inside.name}." if part.inside else ""}{part.name}: {part.why}')
            return 0
        trouble = build(root, test_folder, tests)
        code, log = package(root, 'test', '--skip-build', show=True)
    # "LogTests.testOne" on Linux, "-[MinaTests.LogTests testOne]" on a Mac.
    begun, ran = ({f'{name}.{test}' for name, test in re.findall(rf"Test Case '(?:-\[\w+\.)?(\w+)[. ](\w+)\]?' (?:{how})", log)}
                  for how in ('started', 'passed|failed|skipped'))
    print('\nLeft to the simulator:')
    for path, reasons in SIMULATOR_ONLY.items():
        for signature, reason in ({'': reasons} if isinstance(reasons, str) else reasons).items():
            print(f'- {path}{": " if signature else ""}{signature.rstrip("(")} ({reason})')
    stopped, missing = begun - ran, expected - ran
    if failed := list(dict.fromkeys(re.findall(r'^/.+: error: .+$', log, re.MULTILINE))):
        print('\nFailed:\n' + '\n'.join(failed))
    if stopped:
        print(f'\n{", ".join(stopped)} brought the run down, and {len(expected - begun)} tests did not get their turn. The last lines:\n')
        print('\n'.join(log.splitlines()[-30:]))
    elif missing:
        print(f'\nThese are in MinaTests and did not run: {", ".join(sorted(missing))}')
    if trouble:
        explain(trouble, app)
    if code or trouble or stopped or missing:
        print(f'\nFAILED. {len(ran)} of {len(expected)} tests ran here.')
        return code or 1
    print(f'\n{len(ran)} tests ran here.')
    return 0


if __name__ == '__main__':
    sys.exit(main())
