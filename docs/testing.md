# Foundation checks

Use the [supported Python version](../pyproject.toml) and a POSIX shell (Git Bash or WSL on Windows). The foundation scripts use the standard library. CI checks the minimum and latest stable Python on Windows and Linux, and runs pinned Ruff and actionlint.
Git is needed for revision diagnostics and their tests. The required `foundation`
check aggregates Linux and Windows jobs; both must pass. Each job runs with
default-encoding warnings treated as errors.

```sh
sh scripts/check.sh
# Windows Git Bash, when Python is installed as python rather than python3:
PYTHON=python sh scripts/check.sh
# Strict encoding audit (use python instead of python3 on Windows):
python3 -X warn_default_encoding -W error::EncodingWarning -m unittest discover -s tests
python3 scripts/check_foundation.py --json
python3 scripts/check_foundation.py --ready --json
```

The shared entrypoint validates metadata, versions, skills, local Markdown links, the public documentation build and its HTML links, and unit tests. In PR CI it also requires a documentation impact decision in the PR body. README, catalog and CI use the same entrypoint. Foundation validator JSON includes `ok`, deterministic `errors`, and `ready` (whether discovery checks were requested). Failures exit nonzero.

The [schemas](../schemas/README.md) own field shapes. The Python gate adds internal-path/reference/dependency checks and ready/active semantics. Tests cover multi-error diagnostics, malformed structures, schema/constant parity, SemVer, service generation and rollback, link failures, CI command agreement and ruleset dry-run behavior.

For actual application suites follow the [test contract](../.agents/skills/app-launchpad/references/testing.md) and [evidence rules](../.agents/skills/app-launchpad/references/evidence.md). Record real commands/prerequisites in the relevant service skill after stack selection. `examples/` is synthetic reference material and never execution proof or a cataloged service. Raw local artifacts remain ignored under `qa/local/` or `qa/raw/`.

`PYTHON` selects one executable (a quoted path may contain spaces), not a command
plus arguments. On Windows, use `py -3` to locate/install Python if needed, then
set `PYTHON` to that executable; `PYTHON="py -3"` is not supported. UTF-8 mode is
not required. Symlink tests skip only when the platform denies or lacks symlink
creation; path, collision and lock tests still run. Missing review commits produce
a warning when Git history is available; fetch history or review and refresh the
continuation. Source archives can validate without Git history.

## iPhone compatibility

The iOS 16 deployment target compiled in the arm64 Release build. Simulator testing of the compatibility change on 11 December 2026 covered these combinations. The test runs used the offline demo and isolated API fixtures.

| Simulator | iOS | Result |
| --- | --- | --- |
| iPhone 15 | 17.5 and 27.2 | All 22 tests passed on each runtime |
| iPhone 16 | 18.6 and 27.2 | All 22 tests passed on each runtime |
| iPhone 15 Plus, 15 Pro, 15 Pro Max | 27.2 | Workspace and Inbox UI check passed on each model |
| iPhone 16 Plus, 16 Pro, 16 Pro Max, 16e | 27.2 | Workspace and Inbox UI check passed on each model |

All 95 test executions passed with zero skips. For per-device checks and commands, see the [evidence ledger](../qa/evidence.json). To repeat the checks, choose a compatible simulator in the [Xcode project](../SalesDrone.xcodeproj) and use **Product → Test**.

The iOS 16.4 baseline requires a compatible test device such as iPhone 14. Xcode 27.2 on the development Mac starts simulator support at iOS 17. A hosted macOS 15 runner with Xcode 26.3 also tried to install iOS 16.4, but its catalog did not supply the runtime and Apple’s historical disk image required sign-in. App execution on iOS 16 remains unverified. [Hosted baseline attempt](https://github.com/theharithsa/SalesDrone-Mobile-iOS/actions/runs/48842835899/job/150187150818)
