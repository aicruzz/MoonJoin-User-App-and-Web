# MoonJoin Customer App & Web: engineering and release rules

**Read this file before starting any work in this repository, and follow it.**

These rules are permanent. They were set by the owner on 2026-12-27, and only the owner can change or suspend them. They apply to every ChatGPT account, every Claude account and Claude Code session, every other AI assistant, and every developer, engineer and contractor, for all development, testing, builds and releases.

Project-specific UI, design and workflow instructions are in `CLAUDE.md` and still apply. Where an older instruction, document or memory conflicts with this file on repositories, builds or releases, this file wins.

## 1. Canonical repository

The only canonical Customer App & Web repository is:

`/Users/francisadediran/User app and web`

Never create, use or build from:

- Scratch repositories.
- Git clones or duplicate repositories.
- Temporary Git worktrees.
- Separate release copies.
- Exported working-directory copies used as alternative build repositories.

All development, testing, builds and release preparation must use the canonical repository and the exact approved Git commit.

- Preserve unrelated uncommitted work, and never stage unrelated files.
- Never use `git add .` or `git add -A`. Stage exact files by name.
- Do not delete existing worktrees or release folders without explicit authorization.
- Flutter builds whatever is in the working folder, including uncommitted changes. Before a release build, confirm that HEAD is the approved commit and that the working tree matches it. If it does not, stop and ask the owner how to handle the uncommitted files. Do not work around it with a copy.

## 2. Platform release responsibilities

These responsibilities apply across all five MoonJoin repositories.

| Platform | AI assistants and developers | Owner |
|---|---|---|
| Web | Prepare, test, document, freeze, commit, push, deploy and verify through the established workflow | Explicitly authorizes each production deployment |
| Backend + Admin | Prepare, test, document, freeze, commit, push and deploy approved completed work through the established workflow | Explicitly authorizes each production change |
| Android | Prepare release-ready builds when the owner requests release preparation. **Never upload or publish.** | Personally uploads approved builds to Google Play |
| iOS | Prepare the source handover ZIP from the exact approved frozen commit in the canonical repository. **Never upload or publish.** | Controls App Store Connect publication. The owner's friend builds the ZIP on their Mac with the required Xcode and signing setup |

- Approval of a release is not permission to publish it.
- The owner may postpone Android and iOS publication while other roadmap work continues. An approved mobile release can be complete and ready while its publication is postponed.
- When features later change or improve, prepare the next version for release when instructed.

## 3. Completing a workstream

Every approved workstream must reach its correct release state:

1. Implementation.
2. Appropriate automated and regression tests.
3. Security testing where relevant.
4. Documentation.
5. Freeze of the approved scope.
6. Exact-file Git staging.
7. Commit and push.
8. Verification that local HEAD and the GitHub remote match.
9. Correct deployment, or release-ready handover, for the platform.

Do not declare completion prematurely. This list describes the finished state. It does not authorize a step that needs the owner's approval.

## 4. Production safety

- Never perform an unauthorized production deployment, database write, migration, service restart, cache clearing or configuration change.
- Never move real customer or vendor money for testing without explicit authorization.
- Preserve existing financial, wallet, payout, order and delivery behaviour unless the approved task explicitly changes it.

## 5. Flutter SDK

Verified current baseline (2026-12-27):

- Flutter 3.47.5 stable, revision `6a19cca564`
- Dart 3.13.4
- Executable: `/Users/francisadediran/flutter/bin/flutter`

Check the actual version and revision before every build, and stop if they differ. SDK upgrades must be separately reviewed and approved. Do not silently change SDK versions or dependencies. Older mentions of Flutter 3.38.5 in this repository are out of date.

## 6. Release status on 2026-12-27

This section is a dated record. Check the current state before relying on it.

- **Version 1.0.30 (41) is approved by the owner** as the correct version for the current feature state, from source commit `d006c7b7549f8938489ca09a07484b571a2745c0`.
- **Web:** 1.0.30 (41) is live.
- **Android and iOS:** publication is postponed by the owner. The release was not rejected.
- **Build provenance:** the Android, iOS and Web 1.0.30 (41) builds were produced from separate copies of the approved commit, which breaks the canonical-repository rule clarified afterwards. This was a process violation. It is not a rejection of the approved functionality or version.
- **iOS source ZIP:** independently verified as coming directly from the canonical repository's Git objects. SHA-256 `da0cca1d39057cbaf02da5774ca3ca1c6ef975af2a5490d383048cbe04441366`.
