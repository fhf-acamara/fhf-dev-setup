# fhf-dev-setup

Setup assistant for FHF repositories, as a Claude Code plugin (POC).

A developer opens Claude Code anywhere and says *"quero rodar o fhf-los-dashboard"*.
The `dev-setup` skill finds the repo in the catalog, clones it if needed, checks tools,
access and config, fixes what is safe and explains the rest, starts the app and verifies it.

## Layout

```
.claude-plugin/            plugin + marketplace definitions
skills/dev-setup/
  SKILL.md                 the generic flow (no repo-specific facts)
  scripts/check.sh         runs one check: bash, repo's runtime activation, no prompts, timeout
  catalog/
    SCHEMA.md              manifest format
    <repo>/manifest.yaml   everything one repo needs, its stack included (runtimes, versions,
                           how to install/activate them) — self-contained, nothing shared
    <repo>/*.sh            helper scripts referenced by that manifest
```

## Catalog (POC)

| Repo | Status |
|---|---|
| fhf-los-dashboard | verified 2026-12-08: runs against DEV APIs with no AWS access (local-lib) |
| fhf-react-components | verified as a dependency (build + pack) |
| back-end | to be chosen |

## Install (local, while it is a POC)

```bash
ln -s "$PWD/skills/dev-setup" ~/.claude/skills/dev-setup
```

Later: publish through the org plugin marketplace so it is one install for everyone.

## Adding a repo

Ask Claude to run a repo that is not in the catalog: the skill switches to discovery
mode, drafts a manifest from the repo's README/CI/build files, runs it, and offers the
corrected manifest as a new catalog entry. Review and commit it here.
