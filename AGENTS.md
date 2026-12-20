# AGENTS.md

Short operating guide for AI agents working in this repository. Human-facing
documentation lives in `README.md`; task-specific procedures live in
`.agents/skills/`.

## What this repository is

A small collection of AppArmor profiles for network daemons and helpers, one
shared abstraction, a shared Perl agent knowledge validator, its contract tests, and a manual GitHub Actions validation workflow.

## Architecture

- **Profiles** live at the repository root and are named after the installed
  binary path: `usr.bin.<name>` for `/usr/bin`, `usr.sbin.<name>` for
  `/usr/sbin`. The file name is not the profile name; the profile declaration
  uses the binary basename (for example `usr.bin.radicale` contains
  `profile radicale ...`).
- SimpleXMQ uses separate `usr.local.bin.smp-server` and
  `usr.local.bin.xftp-server` profiles. The Debian updater initializes each
  service in a disposable sibling of its configuration directory before
  publishing the configuration by rename. Keep the published tree read-only.
- SMP, XFTP, and Chat Relay enumerate the NUMA node directory. Keep this permission
  directory-only. Tor configuration checks read an owner-matched temporary
  file under /run with the torrc-check prefix and an eight-character suffix.
- SimpleX Chat relay policy attaches to the dedicated
  `/usr/local/bin/simplex-chat-relay` binary and covers SQLite locks,
  temporary files and optional preview output. Coturn attaches to Debian's
  `/usr/bin/turnserver` and needs IPv4/IPv6 streams and datagrams,
  systemd notification and access to its TLS files and SQLite database.
  Keep both profiles in the Makefile manifest and match the Debian updater
  and package paths.
- `simplex-apache` is a named profile selected by the VPS3 systemd unit.
  Keep Apache read-only on generated sites, ACME challenges, and public relay
  previews. Scope TLS access to the dedicated Apache certificate and key and
  keep the profile in the Makefile manifest.
- **Attachment** is an AppArmor path glob inside the profile declaration. A
  profile only applies when the executed path matches that glob.
- **`abstractions/tor`** holds shared Tor rules (includes, network, devices,
  capabilities, pluggable transports). It is included by `usr.sbin.tor`.
- **`scripts/*.pl`** are installed without the `.pl` suffix. The standalone
  `scripts/validate-agent-knowledge.pl` is the repository validator and is not
  installed. `collect-apparmor-denials.pl` reads journal/audit records and
  writes reports under `/var/log/apparmor-denials` when run as root. Its
  `ausearch` start date is passed as separate locale date/time arguments using
  a two-digit year, which is required by the Debian audit-userspace parser;
  the parser's exit status 1 with `<no matches>` on stderr is treated as an
  empty result rather than a collection failure.
- **`systemd/collect-apparmor-denials.*`** define a restricted root oneshot and
  daily timer. `make install` copies them but does not enable or start them.
- **`Makefile`** installs, loads, syntax-checks, and uninstalls policy. It also
  creates empty `local/<profile-file>` stubs. Profiles end with
  `include if exists <local/<profile-file>>`.
- **Generated state**: `local/` files, installed copies under
  `/etc/apparmor.d`, and helper scripts under `$(PREFIX)/local/bin` are not
  tracked by Git.

## Non-negotiable safety rules

1. **Default to static analysis.** Read files; do not compile, load, enforce,
   complain, disable, install, or uninstall unless the user explicitly asks for
   that action and understands the system impact.
2. **Never run a bare `make`** (the default target is `install`), and never run
   `make install`, `make load`, `make uninstall`, or `make unload-profiles` as a
   validation step. They write `/etc`, `/usr/local`, and kernel policy;
   `uninstall` and `install` abort on diversion
   errors.
3. **Do not use `sudo`, `aa-*`, `apparmor_parser -r`, `dpkg-divert`, or writes
   under `/etc/apparmor.d`** unless the task is explicitly about installation
   or runtime verification and the user authorized it.
4. **Do not weaken confinement to make a denial disappear.** Do not add
   `/** rw`, `ux`, `Ux`, or a `PUx` fallback that can escape to an unconfined
   profile. Grant the narrowest path, permission, capability, or socket family
   that the daemon actually needs, and say why.
5. **Do not invent paths, ports, users, service units, or commands.** If a
   deployment detail is unknown, record it as an open question instead of
   encoding a guess in policy.
6. **Never commit, push, rebase, or rewrite history** unless explicitly asked.
   Do not discard pre-existing work.

## Conventions

- Use `abi <abi/4.0>,` and `include <tunables/global>` at the top of every
  profile.
- Include `abstractions/base`, `abstractions/nameservice`, and
  `abstractions/ssl_certs` unless there is a documented reason not to.
  `abstractions/ssl_certs` already pulls in OpenSSL rules; do not add
  `abstractions/openssl` on top without checking.
- Two-space indentation inside profile blocks. Keep the existing header block:
  title, `# Purpose: ...`, blank comment line, license pointer.
- Declare `flags=(attach_disconnected, enforce, mediate_deleted)` unless the
  file already uses a deliberate variant. A profile is disabled by removing or
  disabling the whole file, not by adding a rule.
- Put site-specific changes in `local/<profile-file>`, not in the shipped
  profile. `make uninstall` removes empty local stubs but preserves non-empty
  overrides; keep external backups anyway.
- Prefer `owner` on per-user data, append-only `a` for logs where possible, and
  explicit socket paths plus the matching `network unix` rules. `owner` means
  "owned by the confined process UID"; it does not mean "installed by a user".
- Preserve the ISC license header. The project is
  `Copyright (c) 2025-2026 David Uhden Collado <david@uhden.dev>`.

## Commands that actually exist

| Purpose | Command | Notes |
| --- | --- | --- |
| Syntax gate (no kernel load) | `make check` | Needs `apparmor_parser` and host AppArmor includes. Compiles in a temp tree with `-Q -K --Werror`. Not hermetic; stops at the first rejected profile. |
| Help | `make help` | Prints targets and a subset of variables. |
| Placeholder | `make test` | Prints "No automated tests defined"; it is not a test suite. |
| Collector | `scripts/collect-apparmor-denials.pl` | Reads journal/audit records and writes reports under `/var/log/apparmor-denials`; the service runs as root and the timer is not enabled by installation. Never invoke it as a test. |
| Install | `make install` | Writes `/etc/apparmor.d`, may run `dpkg-divert`, writes helper scripts and systemd units, creates `local/` stubs. Root normally required. It does not enable or start systemd units. |
| Optional SimpleX deployment | `make install-simplex` | Installs only SMP, XFTP, SimpleX Chat relay, Coturn and simplex-apache with their local stubs. Keep all five in syntax checks and include installed members when loading. |
| Load | `make load` | Depends on `install` and `unload-profiles`; loads installed files with `-r -T -W` and stops at the first failure. Root required. |
| Uninstall | `make uninstall` | Deletes shipped policy and empty `local/<profile-file>` stubs; preserves non-empty overrides; does not unload kernel policy; reports diversion failures. |
| Enforce/complain toggle | `enforce-complain-toggle.pl [--state-file PATH] [--dry-run] downgrade\|restore` | Installed as `enforce-complain-toggle`. Requires `aa-complain`/`aa-enforce` and root for real changes. |
| Duplicate-rule merger | `merge-dupe-rules.pl [--policy-dir DIR] [--apply] [--backup-suffix SUFFIX] [--verbose]` | Dry-run by default. Installed as `merge-dupe-rules`. |
| Agent/skill synchronization | `perl scripts/validate-agent-knowledge.pl --scope worktree` or `--scope range --base <base-ref> --head <head-ref>` | Shared contract 1.0.0; checks substantive updates, instruction structure, references, and configured extensions. |

There is no application build step or AppArmor policy unit-test suite. Run the
shared validator tests with `prove tests/agent_knowledge_validator/test_validator.pl`; GitHub Actions runs them and the worktree
validation on manual dispatch. Do not describe the knowledge validator as a policy
syntax check.

## Validation levels

Keep these distinct in reports:

1. **Static analysis**: reading files, comparing attachments and includes,
   checking that referenced paths and scripts exist. Safe and always allowed.
2. **Syntax check**: `make check` (or a per-profile `apparmor_parser -Q -K
   --Werror -I <include-root> <profile>`), only when execution is authorized.
   This compiles policy but does not load it.
3. **Build/install**: `make install` into a staging `DESTDIR`. Changes files;
   requires authorization. Never present it as a test.
4. **Runtime verification**: loading a profile, switching to complain,
   exercising the daemon, and reading `journalctl -g apparmor` or the audit log.
   Requires root and explicit authorization; never leave a daemon in complain
   mode.

For a documentation-only task, only level 1 applies. State clearly which levels
were actually run and which were skipped.

## Preexisting changes

Before editing, inspect `git status` and `git diff` (or read the files if shell
use is not authorized). Treat unrelated modifications as the user's work: do not
revert, reformat, or "clean up" them. Add only the files needed for the task and
report any collision or suspicious change instead of overwriting it.

## Known traps in this tree

The installed collector service is rendered by `scripts/render-collector-service.sh`.
Review BINDIR both with and without a packaging root before changing the unit.

These are observed in the current sources; document them, do not silently rely
on them:

- `make check` relies on host-installed `abstractions/*`, `tunables/global`, and
  `abi/4.0`, and it creates empty `local/` stubs instead of using real
  overrides.
- `make load` runs `install` and `unload-profiles` first; `unload-profiles`
  uses the installed files but still treats removal failures as warnings.
- `make uninstall` preserves non-empty `local/<profile-file>` overrides, but
  it stops on conflicting diversions or restoration errors. Keep default
  paths intact when their diversion has already been removed.
- The default diversion list covers `usr.sbin.apache2`, `usr.bin.i2pd`,
  `system_tor` and `abstractions/tor`. SimpleX checks package ownership of
  each optional destination and restores matching local diversions on uninstall. Other same-named distro files can be overwritten when diversion is
  unavailable or disabled.
- `enforce-complain-toggle.pl` writes its state file before switching profiles,
  so a partial `downgrade` leaves a snapshot that claims all were enforcing.
- `merge-dupe-rules.pl` scans every regular file under `--policy-dir`
  recursively, including `abstractions/`, `tunables/`, `local/`, and `abi/`, and
  can move comments or include lines that sit between duplicate rules.
- `usr.sbin.tor`'s instance data is not `owner`-qualified, and the Tor
  abstraction executes `obfsproxy` with `PUx`, an unconfined fallback when no
  profile matches.
- `usr.bin.radicale` reads all of `/etc/ssl/private/**`, grants `dac_override`,
  reads `/proc/**`, and its compiler denies cover only one aarch64 GCC 14
  layout.

## Skills

| Skill | Activate when |
| --- | --- |
| `apparmor-profile-authoring` | Creating or editing a profile, abstraction, or local override; choosing rules and exec modes. |
| `daemon-specific-policy-review` | Reviewing Tor, i2pd, monerod, monero-lws, Radicale, OpenDKIM, Fail2Ban, or xd-torrent policy. |
| `apparmor-policy-validation` | Checking syntax, auditing denials, or deciding what "validated" means. |
| `apparmor-installation-and-modes` | Installing, loading, uninstalling, or switching enforce/complain/disabled state. |
| `perl-profile-tooling` | Using or changing `enforce-complain-toggle.pl` or `merge-dupe-rules.pl`. |

## Security maintenance

Keep the private report link in `.github/SECURITY.md` and the issue chooser
aligned. Verify private reporting in GitHub before changing either link.
Review weekly Actions updates in `.github/dependabot.yml` against upstream
release tags and keep each full SHA and version comment in sync.
Keep the manual validation job within its 15-minute budget. Repeated
dispatches at the same commit supersede earlier validation runs.
Run `.github/workflows/shell-analysis.yml` manually after shell changes.
Keep its file list aligned with the shipped scripts, including both
Makefile helpers for profile diversions and collector service rendering.
Use `shellcheck -s sh scripts/*.sh` for the same shell dialect locally.
Verify the ShellCheck archive checksum when updating the tool. Only the
analysis job needs security event write access for SARIF uploads.

## GitHub Actions pin maintenance

`.github/workflows/agent-knowledge-validation.yml` pins every external action
to an immutable 40-character commit SHA; tags and branches are not acceptable.
Update a pin only after verifying the release SHA, and change the `uses:` line
and its trailing `# vX.Y.Z` comment together. Do not change triggers,
permissions, concurrency, job names, or commands while updating a pin.

| Action | Version | Commit SHA |
| --- | --- | --- |
| `actions/checkout` | `v7.0.1` | `3d3c42e5aac5ba805825da76410c181273ba90b1` |
| `actions/upload-artifact` | `v7.0.2` | `cf430e030ddbb5b0abf93d22962f4752f3646cd9` |
| `actions/cache` | `v6.1.0` | `55cc8345863c7cc4c66a329aec7e433d2d1c52a9` |
| `actions/setup-java` | `v6.2.0` | `77dd5b2ce225ea11469928ac317850245a74ae78` |
| `actions/setup-node` | `v7.1.0` | `949feb2413d6458794dcd2491c4babbbce0c15c1` |

Validate a workflow edit with `actionlint .github/workflows/*.yml` and, when a
`yamllint` configuration exists, `yamllint -c <config> .github/workflows`.

## Continuous Agent & Skills Maintenance

Agent instructions and skills are living repository artifacts.

Every repository modification MUST include an agent/skills synchronization step.

Before completing any task, inspect the applicable AGENTS.md and SKILL.md files, update the affected instructions, and validate their consistency with the implementation.

A code change without the corresponding agent knowledge maintenance is considered incomplete.

Never claim completion when the synchronization step has been skipped or has failed.

This requirement applies to every tracked repository change: policy, scripts,
configuration, dependencies, tests, workflows, documentation, and repository
structure. Perform one complete synchronization review at the end of each task;
repeat only if that review or its validation finds an error.

### Required procedure

1. Inspect `AGENTS.md` files from the repository root through the changed
   paths, plus all applicable `.agents/skills/**/SKILL.md` files. Also inspect
   `.github/agents/*.agent.md`, `.github/skills/**/SKILL.md`,
   `.claude/skills/**/SKILL.md`, and tool-specific instructions (for example
   `.github/copilot-instructions.md`, `.cursor/rules/**`, and `CLAUDE.md`) when
   present. Do not assume this list is exhaustive; discover instruction files
   for tools used by this repository.
2. Map changed components to skills using each skill's activation conditions
   and the Skills table above. Review specialized agent instructions for the
   same responsibility. If no skill applies, decide whether a reusable
   procedure warrants a new skill or belongs in an existing one.
3. Update at least one relevant agent instruction or skill for every repository
   change. Make a specific, reusable correction or addition reflecting changed
   behavior, a verified procedure, a changed path/command, or a discovered
   repository convention. Never add timestamps, empty edits, or execution-only
   notes to satisfy the rule. Update every other affected instruction too.
4. When changing agent or skill policy itself, review the whole instruction
   system, including this section, all skill links and names, and the validator
   and validator. Avoid recursive edits: one complete review after the task is
   sufficient unless it finds an error.
5. Run `perl scripts/validate-agent-knowledge.pl --scope worktree` and
   `prove tests/agent_knowledge_validator/test_validator.pl`.
   For committed comparisons, pass both `--base` and `--head` locally; the
   manual workflow validates the checked-out worktree. Review warnings for semantic
   relevance because automation cannot establish it.
6. Report which agents and skills were reviewed, which instruction files
   changed, what reusable knowledge was added or corrected, commands actually
   run, and synchronization status.

### Agent and skill authoring requirements

- Every specialized agent must include a **Post-Change Knowledge
  Synchronization** section requiring review of its related skills and own
  instructions after any repository modification, updates for reusable
  findings or changed behavior, applicable validation, and a synchronization
  result in its final report.
- Every `SKILL.md` must preserve its Agent Skills YAML frontmatter and include a
  **Maintenance & Continuous Learning** section. When used for a repository
  modification, review and update it for changed procedures, tools,
  configuration, assumptions, reusable findings, corrections, examples, and
  validation. Exclude execution-specific notes that will not help future use.
- Create a skill only for a distinct, reusable workflow without an appropriate
  existing skill. Otherwise extend the closest skill and its activation
  conditions. Keep agent and skill responsibilities and cross-references
  aligned.

### Shared Agent Knowledge Validation Contract

Use `perl scripts/validate-agent-knowledge.pl --scope worktree` for local
changes and `prove tests/agent_knowledge_validator/test_validator.pl`
for its contract tests. The validator requires Perl 5.14+ (JSON::PP core) and Git, uses only
core Perl modules, and publishes contract version `1.0.0`. All
adopting repositories share the same CLI, AK001-AK006 identifiers, output
schema, and exit codes (`0` pass, `1` policy failure, `2` execution/configuration
error). To compare committed revisions locally, pass both with
`--scope range --base BASE_REF --head HEAD_REF`; compare from their merge base.

Read [Agent Knowledge Validation Contract](docs/agent-knowledge-validation.md)
for the complete rules, JSON schema, optional repository configuration,
warning semantics, and extension process. AK004 and AK006 can require human
review; their warnings do not prove or disprove semantic correctness. Keep the
canonical script and black-box Perl suite byte-identical across adopting
repositories. Repository-specific requirements belong in the documented TOML
configuration or a stable `AKX...` extension, never in a private fork of the
shared rules. All workflows are manual-only: start them from the Actions
tab or with `gh workflow run`; the agent workflow runs the same tests and
worktree validation and does not edit files or require secrets.

### Mandatory Definition of Done

- [ ] Repository changes implemented.
- [ ] Relevant agent instructions reviewed.
- [ ] Relevant skills reviewed.
- [ ] Affected AGENTS.md / SKILL.md files updated.
- [ ] Obsolete knowledge removed.
- [ ] New reusable knowledge incorporated.
- [ ] Agent and skill references validated.
- [ ] Automated maintenance checks passed.
- [ ] Final synchronization status reported.

If a check fails, correct it or explicitly declare the task incomplete and
identify the limitation. The final report must contain **Agent & Skills
Synchronization** with agents reviewed, skills reviewed, instruction files
updated, knowledge incorporated/corrected, validations actually run, and
**PASS** or **FAIL**. The automated validator checks structural conditions and
detectable local references only; human review must establish semantic
relevance. Never report a check as passed unless it ran successfully.

## License

ISC. See `LICENSE`; preserve the copyright and permission notice in copies.
