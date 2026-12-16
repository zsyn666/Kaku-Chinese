---
paths:
  - ".github/workflows/**"
---

# CI workflows

Moved from the root `AGENTS.md` Repository Map; the map keeps a one-line pointer here.

- `.github/workflows/checks.yml` - fast correctness gates on pushes to `main` and on pull requests, with a `paths` filter that skips `**.md` and assets, so a docs-only change gets no CI at all, except the files a later positive pattern brings back because a check reads or the build embeds them (`docs/incidents.md`, `.github/RELEASE_NOTES.md`, `assets/logo.png`, and the guidance files `scripts/check_guidance_budget.py` and `scripts/check_source_bans.py` read: every `AGENTS.md`, `.claude/rules/`, `.claude/references/`, `.agents/skills/*/SKILL.md`); `scripts/test_ci_paths.py` fails when a code file, an `include_bytes!`/`include_str!` target or a listed read file would be skipped. Three macOS jobs: Unit Tests, Clippy (which also carries the source guards and stands in for `cargo check`, scoped to the lint-opt-in crates, not the workspace), and Scripts and Release Checks (browser terminal regressions, release notes, config version, incident ledger, shell smoke tests, shellcheck); Format and Relay Build run on Linux, and so does Security Audit. The runner caps macOS jobs at five across all workflows, and Build Validation takes two, so a sixth macOS job queues.
- `.github/workflows/build-validation.yml` - release-shaped builds with the shipped `release-opt` profile: one job per architecture in parallel, then assemble the universal bundle and run the CLI smoke tests on it; runs on build-pipeline changes, daily (skipped when that commit already passed), or on dispatch. `release.sh` preflight requires its latest run green and the latest Security Audit run not failed, and skips its local fmt/check/test when CI Checks already passed on HEAD.

- `sync-upstream.yml` pins the upstream revision before selecting Linux for no-op runs or macOS for merge validation. Recheck the ecdsa security floor after taking an upstream lockfile.
- `nightly.yml` reuses both architecture binaries to package the universal build without recompiling. Publish a verified prerelease per Shanghai date and commit, then update the fixed `nightly` downloads and advance only that rolling tag. Shell checks use SHA-256 pinned binaries from `scripts/install_ci_tools.sh` to avoid compiling LLVM on Intel. macOS jobs prefer Intel and switch to ARM on rerun. `retry-hosted-runner.yml` allows one automatic retry for Sync, Nightly, Checks or Build Validation on main when GitHub confirms all failures were unassigned runners or disconnected architecture builds and main has not moved.
