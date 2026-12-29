# Local CI

The maintainer disabled the project CI and release Actions workflows on
2026-11-11. Run tests and release tools directly on this Mac. The retained
workflow definitions are optional and must be explicitly re-enabled to run.

To test directly on the Mac without dispatching an Actions run, use a
Mac with Xcode 27.3 or later and a Python 3.15 virtual environment with the project's requirements and the
Homebrew GDAL bindings available. Run its Python with `scripts/ci_macos.py`
from a clean checkout. The same suite runs the native, conversion, and
recovery checks.

The native round-trip test runs the hidden Mac interface against a temporary
copy of the packaged conversion engine, using a disposable home. It checks
deferred relaunch state, incoming Finder requests, a changed file in a batch,
retry with video settings, cancellation, image measurement, a PNG → PDF → PNG round trip, and queue recovery after a
projection or attributes file changes. The relaunch callback is simulated.
This test never downloads an app update.

The native localization test loads packaged English and French resources,
checks Canadian French and English fallback, and exercises the converter at
two window sizes. It uses a separate test app and disposable preferences.

If re-enabled, the workflows target the registered Mac runner
`samuel-mac-ultraconvert`, selected by `[ultraconvert, local-macos]`.
There are no GitHub-hosted runner fallbacks. Jobs queue while this Mac is
asleep or offline; GitHub does not substitute a hosted machine.

Only owner-triggered main pushes, main dispatches and version-tag validation
are eligible. Public pull requests do not start CI. Review external changes
and run them in a disposable environment before merging. Runner labels select
jobs; they do not isolate repositories sharing the same user or host.

Native CI uses the installed Python 3.15 and public conversion engines with a
temporary virtual environment. It compiles an ad-hoc development app, creates
Finder actions in a disposable fixture home, runs both complete generated
format/edge suites, all maintained Swift smoke suites, the security,
batch, installer, diagnostics, PDF, compression, release and runtime suites, and the actual
setup checks against that fixture home. Native installer tests explicitly use
the freshly built app. UI tests use unique preference domains.

Validation jobs never invoke the user installer or the normal app entrypoint,
register owner Finder services, replace the installed app, read owner automation
state, change system packages, or sign with an owner credential. Temporary
builds and interpreters are removed. The separate release job uses the local
Keychain to sign and notarize public artifacts. Generated JSON evidence has
three-day retention; artifact storage is distinct from runner compute billing.

GitHub-managed Dependabot and Dependency Graph jobs are separate from these
project workflows. They can still appear on GitHub-hosted Linux infrastructure;
standard Dependabot usage is free and GitHub does not support Dependabot on
self-hosted runners for public repositories. Dependency alerts remain enabled.
See [GitHub’s Dependabot compute notice](https://github.blog/changelog/2025-06-23-upcoming-change-dependabot-compute-migration-to-github-actions/)
and [runner limitations](https://docs.github.com/en/code-security/concepts/supply-chain-security/dependabot-on-actions).
No billed macOS runner is selected by this project’s workflows. This runner
policy does not set an account-wide spending limit or cover other repositories.
