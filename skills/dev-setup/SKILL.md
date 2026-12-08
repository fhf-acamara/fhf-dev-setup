---
name: dev-setup
description: Setup assistant for FHF repositories. Use when a developer asks to run, set up, install, clone or get started with a project (e.g. "I want to run fhf-los-dashboard", "run the LOS front-end", "set up my environment for X"), in any language, or when their local environment for one of these projects is broken. Handles the whole path — finding the repo, cloning it if needed, checking tools, access and config, fixing or explaining every failure, starting the app and verifying it.
---

# dev-setup — get any FHF repo running

The developer may have never run the project and may not have it cloned.

- Talk in the developer's language, but write everything that goes into this repo
  (manifests, scripts, docs, catalog updates) in English.
- Be concrete: every problem ends as "fixed", or with the exact command, person or link
  they need.

This file is generic. What each repo needs lives in the **catalog** next to it:
`catalog/<repo>/manifest.yaml` (format: `catalog/SCHEMA.md`) plus that folder's helper
scripts. Paths below are relative to this skill's folder.

## The flow

| # | Step | Result |
|---|---|---|
| 1 | Identify the repo | the manifest to follow |
| 2 | Workspace and clone | the repo on disk |
| 3 | Runtimes | the activation chain (right Node / Java / Python) |
| 4 | Diagnose | one status table, nothing changed yet |
| 5 | Resolve | blockers fixed or handed to the developer |
| 6 | Run and verify | the app up and checked |
| 7 | Report and learn | summary, undo commands, catalog updates |

Hard rules, at every step:
- Never type passwords, MFA codes, tokens or secrets. MFA, SSO and app logins are done by
  the developer.
- Never print secret values.
- Never write scripts or wrappers for MFA or credentials, and never create helper scripts
  the manifest does not list. Use the manifest's commands, or give them to the developer.
- Never commit, push, or change branches as part of setup.

---

## 1. Identify the repo

1. Match the request against catalog folder names and each manifest's `name`, `aliases`
   and `summary`. If more than one fits, ask which one.
2. If none fits, go to **Discovery mode** (end of this file).
3. Read the whole manifest before doing anything else. Also read the manifests listed in
   its `related` section, since alternatives may need them.

## 2. Workspace and clone

**Workspace** = the folder where repos live side by side.
- Read it from `~/.config/fhf-dev-setup/workspace` (one line, absolute path).
- If that file is missing, propose a default: the parent of the current folder if it
  already holds git repos, else `~/Documents/Git`. Confirm it once and save it.

**Repo path** = `<workspace>/<name>`.
- **Not cloned:** test access with `git ls-remote <repo.url> <repo.default_branch>`.
  - Fails → BLOCKER (see `access` → `github`).
  - Works → clone over HTTPS on `repo.default_branch`.
- **Already cloned:** run `git fetch`, then report the branch, uncommitted changes and how
  far it is behind upstream. Never switch branches, pull, stash or reset without the
  developer's yes.

## 3. Runtimes

Handle only the runtimes this manifest lists, nothing else. For each one:

1. Take the first entry in `managers` whose `present` check passes.
2. Run its `installed` check.
   - **Passes** → add its `activate` to the **activation chain**.
   - **Fails** → try the next present manager. If none has the version, it is a BLOCKER
     (`blocking: true`) or WARN. The fix is that manager's `install`; run it yourself
     only if `install_safe: true`. Re-check afterwards.
3. Run `verify` with the chain applied and show the version.

Then add the manifest's top-level `activate` entries, if any.

The chain prefixes **every** command for this repo from now on: checks, install, scripts
and `run.start`. Never change the developer's global default version.

## 4. Diagnose — check everything before changing anything

Run each `tools`, `access` and `config` check from the repo root:

```bash
SETUP_ACTIVATE='<chain>' scripts/check.sh <id> '<check>' [timeout-seconds]
```

**Test every path, not just the first one.** When an access has an `alternative`, both
are ways to the same goal (e.g. the private package from CodeArtifact, or built from a
local clone). Check all of them now, before recommending anything:
- **The access path.** With `needs_mfa: true`, run its `check` first: it uses the saved
  MFA session, so it passes in any terminal while the session is valid → OK. If it fails,
  run `has_mfa_setup`: passes → status MFA (the developer needs to run `mfa_login`);
  fails → BLOCKER "MFA not set up".
- **Each alternative's path.** Run every entry in its `checks` (for example, read access
  to the repo it clones). All pass → ALT. Any fails → BLOCKER, with that check's `request`.

Classify each result:

| Status | Meaning |
|---|---|
| OK | check passed |
| WARN | failed, but `blocking: false` and nothing depends on it |
| ALT | failed, but an `alternative` whose `checks` all pass can replace it |
| MFA | works once the developer types their MFA code in their own terminal |
| BLOCKER | failed and `blocking: true`: the app cannot run until it is fixed |
| MANUAL | `check: null`: ask the developer |

Show **one table** (item · status · found · next step), runtimes from step 3 included.

Then, for every requirement with more than one path, show a **paths table**:

| Path | Result | Missing | How to get it |
|---|---|---|---|
| CodeArtifact | BLOCKER | MFA not set up | `mfa_guide` link |
| Local build (local-lib) | BLOCKER | no access to fhf-react-components | `request` text |

If every path is blocked, say so plainly: "Both paths were tested and neither works yet",
list what is missing for each, recommend which one to request first, and stop that
requirement there. Never start a blocked path (no cloning, no install attempts).

Finally, list the BLOCKERs in the order they must be solved.

## 5. Resolve

Go through the BLOCKERs and ALTs in manifest order:

- **`fix` with `fix_safe: true`** → run it, then re-run the check.
- **Any other fix** → show the exact command, say why, and let the developer run it.
- **Access with an `alternative`** → using the paths table from step 4, recommend the
  faster path that is not blocked. Run the alternative's `steps` only after the developer
  agrees. If all paths are blocked, there is nothing to run: hand over the requests.
- **Access with `needs_mfa: true`** (when the developer chooses that path) → the MFA code
  is always typed by the developer, in their own terminal; never ask for it in chat.
  1. If `has_mfa_setup` fails, send the `mfa_guide` link for the one-time setup (or offer
     the alternative) and wait.
  2. Give the developer the `mfa_login` command, exactly as in the manifest, to run once in
     any terminal with their code in place of `<MFA_CODE>`. It saves a temporary session to
     an AWS profile that every terminal, and your own shell, can use. Don't use scripts
     that keep the session only in one terminal (like `source mfa`).
  3. When they say it is done, re-run the access `check`, then continue with `howto`
     yourself. When the session expires, ask for `mfa_login` again.
  4. As soon as nothing left needs AWS, run `mfa_logout` (see step 7).
- **Config with secrets** (`config[].sources`) → never invent, print or copy values. Say
  where to get them and which keys are missing (names only).
- **A command fails** → first match its output against `known_errors` (this manifest and
  `related` ones). No match → read the error, diagnose, fix or explain, and note it for
  the report.

## 6. Run and verify

1. Start `run.start` in the background, with the activation chain and `run.env`.
2. Wait for `run.ready`.
3. Follow `run.verify`. Open URLs in the browser pane when available. When a login page
   appears, hand over to the developer and wait.
4. Offer `run.optional_checks` (build, tests).

## 7. Report and learn

First, **clean up the MFA session**: if any `mfa_login` was used, run its `mfa_logout`,
whether setup succeeded, failed or was stopped. Say it was removed, and that the next
AWS step will need a new code. The app keeps running; it does not need AWS.

End with:

1. **Running:** what and where (URL, port).
2. **Changed:** everything changed on the machine or in the repo, each with its undo command.
3. **Open items:** each path tested and why it is blocked, missing access and who to ask
   (`request`, `mfa_guide`), warnings left.
4. **Catalog updates:** every new error, wrong check, missing step or outdated fact you hit,
   as a concrete diff to `catalog/<repo>/manifest.yaml`. Offer to apply it to the
   fhf-dev-setup repo so the next developer benefits.

---

## Discovery mode (repo not in the catalog)

1. **Locate it.** Ask for the GitHub name if needed; clone as in step 2.
2. **Read the repo.** README, CLAUDE.md / AGENTS.md, package.json / pom.xml / build.gradle /
   requirements, .nvmrc / .tool-versions / engines, Dockerfile / docker-compose.yml,
   Makefile, .env.example, and CI files (buildspec*.yml, .github/workflows). CI is the most
   reliable source for versions, env sources and private registries.
3. **Find every stack** the repo needs (there can be several) and the version of each.
4. **Draft a manifest** following `catalog/SCHEMA.md`, with full `runtimes` entries for
   this repo's stacks only. If another catalog repo has the same stack, copy its entry
   and adjust the version. Base the managers on what this machine has.
5. **Continue from step 3** with the draft.
6. **At the end**, offer the draft, corrected by what actually happened, as a new catalog
   folder.
