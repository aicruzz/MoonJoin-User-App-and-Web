# MoonJoin Customer App & Web: engineering and release rules

**Read this file before starting any work in this repository, and follow it.**

These rules are permanent. They were set by the owner on 2026-12-27, and only the owner can change or suspend them. They apply to every ChatGPT account, every Claude account and Claude Code session, every other AI assistant, and every developer, engineer and contractor, for all development, testing, builds and releases.

Project-specific UI, design and workflow instructions are in `CLAUDE.md` and still apply. Where an older instruction, document or memory conflicts with this file on repositories, builds or releases, this file wins.

## 1. Source of truth

Each MoonJoin application has one authoritative canonical repository. For Customer App & Web it is:

`/Users/francisadediran/User app and web`

- Approved development originates in this canonical repository. Approved changes are committed there and pushed to its GitHub repository, `aicruzz/MoonJoin-User-App-and-Web`.
- GitHub is the authoritative version-control source for approved commits and release provenance.
- Never create an independent development history or a competing source of truth.
- Preserve unrelated uncommitted work, and never stage unrelated files.
- Never use `git add .` or `git add -A`. Stage exact files by name.
- Do not delete existing worktrees or release folders without explicit authorization.

### Builds and controlled derivatives

Git clones, temporary Git worktrees, controlled build directories, release copies, Git archives and source handover ZIPs are legitimate engineering tools when properly controlled. A derivative build environment is not a source of truth.

Builds and releases may use a controlled derivative directory, provided that:

- Its source is traceable to the exact approved canonical/GitHub commit.
- Its contents are verified against that commit.
- No uncommitted or unapproved changes are accidentally included.
- The release record identifies the exact source commit and build environment.
- It does not become a place for independent development. Any fix is made in the canonical repository, committed and pushed, and then built from the new approved commit.

Flutter builds whatever is in the folder, including uncommitted changes. The canonical working directory does not have to be completely clean if a controlled, verified build process keeps unrelated uncommitted work out of the build. Never force stashing, restoring or deleting unrelated work to make a build possible.

## 2. Platform release responsibilities

These responsibilities apply across all five MoonJoin repositories.

| Platform | AI assistants and developers | Owner |
|---|---|---|
| Web | Prepare, test, document, freeze, commit, push, deploy and verify live through the established authorized workflow | Explicitly authorizes each production deployment |
| Backend + Admin | Prepare, test, document, freeze, commit, push, deploy and verify live approved completed work through the established authorized workflow | Explicitly authorizes each production change |
| Android | Prepare release-ready builds when the owner requests release preparation. **Never upload or publish.** | Personally uploads approved builds to Google Play |
| iOS | Prepare the source handover ZIP from the exact approved frozen commit. **Never upload or publish.** | Controls App Store Connect publication. The owner's friend builds the ZIP on their Mac with the required Xcode and signing setup |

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
- **Build provenance:** the Android, iOS and Web 1.0.30 (41) builds were produced in separate derivative directories (a Git clone for Android and iOS, a `git archive` export for Web) whose source was verified against the approved commit. That is permitted under section 1. An earlier version of this file called it a process violation; the owner has since corrected that rule.
- **iOS source ZIP:** independently verified as coming directly from the canonical repository's Git objects. SHA-256 `da0cca1d39057cbaf02da5774ca3ca1c6ef975af2a5490d383048cbe04441366`.
