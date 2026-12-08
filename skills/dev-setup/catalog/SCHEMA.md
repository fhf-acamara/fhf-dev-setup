# Catalog manifest format

Each repo has one folder: `catalog/<repo-name>/manifest.yaml`, plus any helper scripts
the manifest uses (paths are relative to that folder).

**Every repo is self-contained, stack included.** The manifest says which runtimes the
repo needs *and* how to check, install and activate them. Nothing is shared: adding a
folder adds a repo, deleting it removes the repo completely. Two repos on the same stack
each carry their own `runtimes` entry (copy it from the other manifest).

## How commands run

- Every `check`, `install`, `activate`, `fix` and `run` command is a **bash** command,
  run from the **repo root** by `scripts/check.sh` (stdin closed, timeout).
- The repo's **activation chain** (built from `runtimes`) runs first, so the right
  Node / Java / Python is active.
- Exit code 0 = OK. `check: null` = cannot be checked automatically; the skill asks the
  developer.

## Sections

A manifest has these sections, in the order the skill uses them:

| Section | Answers | Required |
|---|---|---|
| identity | What is this repo, where is it, what else does it need? | yes |
| `runtimes` | Which language runtimes, which version, how to install/activate | if any |
| `tools` | Other programs on the machine (git, yarn, docker, free ports) | yes |
| `access` | Accounts and permissions (GitHub, AWS, Okta) | yes |
| `config` | Files the developer must create (`.env`, `application-local.yml`) | if any |
| `alternatives` | Ways around a missing access | if any |
| `install`, `run` | Install dependencies, start the app, check it is up | yes |
| `known_errors` | Error text → cause → fix | grows over time |

### Identity

| Field | Meaning |
|---|---|
| `name` | Repo name. Same as the catalog folder and the clone folder. |
| `aliases` | How people call it ("los front", "spark"). Used to match the request. |
| `summary` | One paragraph: what it is, and what "running" means. |
| `last_verified` | Date someone last ran the full flow successfully. |
| `repo.url` | HTTPS clone URL. |
| `repo.default_branch` | Branch to clone. |
| `related[]` | Other catalog repos this one may need: `name`, `why`. |

### `runtimes[]`

One entry per runtime (node, java, python, docker…).

| Field | Meaning |
|---|---|
| `name` | Runtime name. |
| `version` | Major or major.minor. Omit if the stack has no versions. |
| `blocking` | `false` = other versions are known to work (say which in `why`). |
| `why` | Where the version comes from, what was tested. |
| `source` | File the version was read from (`.nvmrc`, `pom.xml`, `buildspec.yml`). |
| `verify` | Command that prints the active version. |
| `managers[]` | Ways to get that version, in preference order (table below). |

Each manager:

| Field | Meaning |
|---|---|
| `id` | `nvm`, `sdkman`, `uv`, `pyenv`, `system`… |
| `present` | Is this manager on the machine? The first one that passes is used. |
| `installed` | Is the required version installed under it? |
| `install` | Command that installs the required version. |
| `install_safe` | `true` = the skill may run `install` without asking. |
| `activate` | Makes this version current in one shell. `"true"` if nothing is needed. |

Optional top-level `activate: [<command>]` adds repo-level activation after the runtimes
(for example `. .venv/bin/activate`).

### `tools[]`

| Field | Meaning |
|---|---|
| `id` | Short name (`git`, `yarn`, `port-3000`). |
| `label` | How to name it to the developer, in plain words ("port 3000 (must be free)"). |
| `check` | Passes if the tool is usable. |
| `blocking` | `true` = the app cannot run without it. |
| `why` | Optional. Why it matters, or what was tested. |
| `want` | Optional. Version or rule, for humans. |
| `fix`, `fix_safe` | Optional. Command that fixes it; `fix_safe: true` = may run without asking. |
| `install` | Optional. How to install it when `fix` is not a single command. |

### `access[]`

| Field | Meaning |
|---|---|
| `id` | Short name (`github`, `codeartifact`). |
| `label` | How to name it to the developer ("the AWS package registry (CodeArtifact)"). |
| `for` | What needs this access. |
| `check` | Passes if the developer has it, or `null`. |
| `needs_mfa` | `true` = only works with an MFA session. `check` must use the saved session profile, so it can pass in any terminal. |
| `mfa_guide` | Required when `needs_mfa`. Link to the one-time MFA setup guide. |
| `has_mfa_setup` | Required when `needs_mfa`. Passes if that one-time setup is done (works without MFA). |
| `mfa_login` | Required when `needs_mfa`. Command the skill runs once with `<MFA_CODE>` replaced by a fresh code the developer gives in chat; saves a temporary session to an AWS profile usable from every terminal. Its `--duration-seconds` sets how long the session lasts. |
| `mfa_logout` | Required when `needs_mfa`. Removes that saved session; the skill runs it at the end of setup. |
| `blocking` | `true` = the app cannot run without it. |
| `alternative` | Optional. Key in `alternatives` that avoids this access. |
| `request` | Who to ask, and how. |
| `howto` | Optional. How to use it once granted. With `needs_mfa`: what to run after `mfa_login`, using the session profile. |

A repo that installs packages from AWS CodeArtifact also gets `<repo>/codeartifact.mk`, included by
the root Makefile, so `make mfa <code> <repo>` does MFA login, install, logout in one command. It sets
`<repo>.domain`, `.repo`, `.format` (npm, maven, pypi), `.pkg`, `.dir` and `<repo>.install`, a shell
snippet run with `$$token` and `$$url` already set (see `fhf-los-dashboard/codeartifact.mk`).
The MFA part stays generic in the Makefile; each repo has its own domain (front end:
`fhf-react-packages`, back end: probably `dev-nlos`, to be confirmed).

### `config[]`

| Field | Meaning |
|---|---|
| `id`, `file` | Short name and path of the file to create. |
| `label` | How to name it to the developer ("the .env file with the DEV settings"). |
| `template` | Optional. File to start from. |
| `check` | Passes if the file exists and looks filled in. |
| `blocking` | `true` = the app cannot run without it. |
| `required_keys_cmd` | Optional. Lists the keys the code actually reads. |
| `optional_keys` | Optional. Key patterns that may stay empty. |
| `sources` | Where the values come from. The skill never invents or prints them. |
| `open_issue` | Optional. Known gap to fix. |

### `alternatives.<key>`

| Field | Meaning |
|---|---|
| `replaces` | The access `id` it avoids. |
| `requires` | What the developer needs instead, in words. |
| `checks[]` | Commands that prove `requires` is met: `id`, `label`, `check`, `request`. Run during diagnosis; any failure blocks this path. |
| `steps` | Commands to run; scripts are relative to this catalog folder. |
| `undo` | Command that reverts it. |
| `caveats` | What to know before choosing it. |

### `install` and `run`

| Field | Meaning |
|---|---|
| `install.default` | Command that installs dependencies. |
| `install.with_alternative` | Alternative whose steps replace `install.default` when used. |
| `run.env` | Non-secret environment variables the commands need. |
| `run.start` | Command that starts the app (runs in the background). |
| `run.ready` | URL or log line that means "up". |
| `run.verify` | Steps to confirm it works (the developer does any login). |
| `run.optional_checks` | Extra commands to offer (build, tests). |

### `known_errors[]`

| Field | Meaning |
|---|---|
| `match` | Substring or regex of the error output. |
| `cause` | Why it happens. |
| `fix` | What to do. |

## Minimal example (illustrative, not a real repo)

```yaml
name: my-service
aliases: [my api]
summary: Spring Boot API. Running means http://localhost:8080/actuator/health is UP.
last_verified: 2026-12-08

repo:
  url: https://github.com/<org>/my-service.git
  default_branch: main

runtimes:
  - name: java
    version: "21"
    blocking: true
    source: pom.xml (java.version)
    verify: java -version
    managers:
      - id: sdkman
        present:      '[ -s "$HOME/.sdkman/bin/sdkman-init.sh" ]'
        installed:    . "$HOME/.sdkman/bin/sdkman-init.sh" && sdk home java 21.0.5-tem
        install:      . "$HOME/.sdkman/bin/sdkman-init.sh" && sdk install java 21.0.5-tem
        install_safe: true
        activate:     . "$HOME/.sdkman/bin/sdkman-init.sh" && sdk use java 21.0.5-tem >/dev/null

tools:
  - id: docker
    check: docker info
    blocking: true

access:
  - id: github
    for: Cloning the repo
    check: git ls-remote --heads https://github.com/<org>/my-service.git main
    needs_mfa: false
    blocking: true
    request: Ask your lead.

install:
  default: ./mvnw -q -DskipTests install

run:
  start: ./mvnw spring-boot:run
  ready: http://localhost:8080/actuator/health
  verify:
    - curl localhost:8080/actuator/health — expect "UP".

known_errors: []
```
