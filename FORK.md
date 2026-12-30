# This fork

An unofficial fork of [T3 Code](https://github.com/pingdotgg/t3code) that follows upstream's stable releases and keeps a few patches on top. It is not made, endorsed, or supported by T3 Tools, Inc.

| Branch                          | What it holds                                                                         |
| ------------------------------- | ------------------------------------------------------------------------------------- |
| `fork/patches`                  | Upstream's latest release plus the patches, one commit each. Releases are built here. |
| `main`                          | Upstream's latest release plus the fork's workflows and this file. No patches.        |
| `fork/rerere`                   | Saved conflict resolutions. Created the first time you save one.                      |
| `fork/next`, `fork/next-main`   | Candidates the last sync tested. Safe to delete.                                      |

List the patches: `git log --oneline "$(git merge-base origin/main origin/fork/patches)..origin/fork/patches"`

## How sync works

**Fork sync** runs every 6 hours. When upstream has a new stable release, it:

1. rebases `fork/patches` onto the release tag, replaying saved conflict resolutions,
2. merges the same release into `main`,
3. lints, typechecks, builds, and tests the result,
4. force-pushes `fork/patches` (with a lease), fast-forwards `main`, and starts **Fork release**.

If any step fails, nothing changes and an issue says why. It tries again when `fork/patches` or `main` changes, or when you run it by hand.

It follows releases, not upstream `main`, because a T3 Code client asks its server to run the client's exact version. The fork therefore has to publish the same version numbers as upstream. Releases have also been through upstream's nightlies, while `main` changes many times a day. A daily job still tries the patches on upstream `main` and opens an issue if the next release will conflict.

**Fork release** builds every platform with upstream's `release-desktop.yml` and publishes `vX.Y.Z` here. Before publishing, it checks that the macOS apps and the Linux x64 CLI update from this repository.

## Resolving a conflict

From a clone of this fork with `main` checked out:

```sh
git pull
.github/fork/sync.sh rebase        # or: rebase v0.1.19, rebase main
cd ../<clone>-patches              # the script prints the path
# fix the files, then for each conflict:
git add -A && git rebase --continue
```

For a release, publish the result and let CI take over:

```sh
git push --force-with-lease origin HEAD:fork/patches
cd - && .github/fork/sync.sh save-rerere
git worktree remove ../<clone>-patches
gh workflow run fork-sync.yml
```

If you rebased onto `main` to get ahead of a release, only run `save-rerere`. Do not push that result: releases are built from release tags.

## Adding a patch

```sh
git fetch origin && git switch -c my-patch origin/fork/patches
# commit, one commit per patch
git push origin HEAD:fork/patches
gh workflow run fork-release.yml -f version=<current version> -f replace=true
```

A replaced release keeps its version number, so apps already on that version do not see an update, and `t3 update` and `install.sh` skip a version that is already downloaded. Those machines get the patch with the next upstream release. To drop or edit a patch, use `git rebase -i` and `git push --force-with-lease`.

Prefer new files and one-line edits: every line you touch in upstream's files is a line that can conflict.

## Where installs update from

| Install                               | Updates from this fork because                                      |
| ------------------------------------- | ------------------------------------------------------------------- |
| Desktop app                           | electron-builder bakes in the repository that ran the build         |
| `t3 update`, background service, SSH  | the "update from this fork's releases" patch (`cliRelease.ts`)      |
| New CLI install                       | `install.sh` and `install.ps1` attached to each release             |

```sh
curl -fsSL https://github.com/yuvalkarif/t3code/releases/latest/download/install.sh | sh
```

- **An install of stock T3 Code stays stock.** Install a build from this fork once to switch it. `npx t3` and t3.codes also stay stock.
- **macOS does not auto-update unsigned apps.** The app finds the update but cannot install it, so download the DMG from the releases page. See [signing](#signing-optional).
- **There are no nightlies here.** Stay on the Stable update track.
- A stock desktop app can still install this fork's server on SSH machines: start it with `T3CODE_RELEASE_BASE_URL=https://github.com/yuvalkarif/t3code/releases/download`.

## Setup

1. **Settings → Actions → General**: allow all actions. The default read-only workflow permissions are enough.
2. **`FORK_SYNC_TOKEN`**: a [fine-grained token](https://github.com/settings/personal-access-tokens/new) for this repository only, with **Contents** and **Workflows** set to read and write. The built-in token cannot push upstream's workflow changes. Save it with `gh secret set FORK_SYNC_TOKEN -R yuvalkarif/t3code`. When it expires, the next sync opens an issue.
3. Branch rules, if you add any, must let that token push to `main` and force-push `fork/patches`.
4. **Turn off upstream's workflows.** They wait for runners this fork does not have:

   ```sh
   for w in ci.yml release.yml deploy-relay.yml mobile-android-apk.yml pr-limits.yml pr-vouch.yml \
     relay-preview-cleanup.yml stale-needs-more-info.yml thread-transfer-report.yml; do
     gh workflow disable "$w" -R yuvalkarif/t3code
   done
   ```

### Signing (optional)

Builds are unsigned without these secrets, so macOS and Windows warn on first launch.

- **macOS** needs a paid Apple Developer account, the secrets and variables in [the release runbook](docs/operations/03_release.md#apple-signing-and-notarization-macos), and a patch that changes `DESKTOP_APP_ID`. `com.t3tools.t3code` belongs to T3 Tools, so Apple will not issue you a profile for it.
- **Windows** needs the Azure Trusted Signing secrets in the same runbook. Unsigned Windows and Linux builds still auto-update.

### Branding

[TRADEMARK.md](TRADEMARK.md) asks forks that distribute builds to replace the T3 Code name and icons. These builds keep them and are only labelled unofficial on the release page. Rebrand before you share them with other people.

## Local clones

This fork's `vX.Y.Z` tags point at its own builds, not upstream's. Do not run `git fetch upstream --tags`. Fetch them under another name:

```sh
git fetch --no-tags https://github.com/pingdotgg/t3code "+refs/tags/v0.1.*:refs/upstream-tags/v0.1.*"
```
