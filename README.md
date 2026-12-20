# apparmor.d

Collection of AppArmor profiles and abstractions for common daemons
(Tor, i2pd, Monero `monerod`, Monero Light Wallet Server `monero-lws-daemon`,
Radicale, OpenDKIM, Fail2Ban, xd-torrent, SimpleXMQ SMP and XFTP, SimpleX Chat
relays, and Coturn), plus utilities to manage them.

Main contents
- Profiles: `usr.sbin.tor`, `usr.bin.i2pd`, `usr.bin.monerod`, `usr.bin.monero-lws-daemon`, `usr.bin.radicale`, `usr.sbin.opendkim`, `usr.bin.xd-torrent`, `usr.bin.fail2ban-server`, `usr.local.bin.smp-server`, `usr.local.bin.xftp-server`, `usr.local.bin.simplex-chat-relay`, `usr.bin.turnserver`, `simplex-apache`
- Abstractions: `abstractions/tor`
- Helper scripts: `scripts/enforce-complain-toggle.pl`, `scripts/merge-dupe-rules.pl`, `scripts/collect-apparmor-denials.pl`
- systemd units: `systemd/collect-apparmor-denials.service` and `.timer`
- `Makefile`: installs profiles, abstractions and helper scripts
- `AGENTS.md` and `.agents/skills/`: agent instructions and task procedures
- `scripts/validate-agent-knowledge.pl`: shared Perl 5.14+ (JSON::PP core) core-module
  validator for agent and skill maintenance; contract tests and a manual
  validation workflow run in GitHub Actions

## Policy and tool architecture

Each root `usr.*` file is an independently loaded profile source; its filename
follows the installed executable path, while its `profile` declaration names
the confined application. Each includes
host-provided abstractions and an optional `local/<source-filename>` site
override. Those optional overrides are installation state and are not shipped
in this repository.

`abstractions/tor` is the only repository-owned shared policy fragment. The
Tor profile includes it; it adds name service and OpenSSL rules, network
families, capabilities, device and system reads, and pluggable transport
execution modes. Because an abstraction contributes rules to its caller, its
permissions must be reviewed together with `usr.sbin.tor`. Other referenced
abstractions, `tunables/global`, and `abi/4.0` come from the host AppArmor
installation. There are no repository-owned tunables, aliases, ABI fragments,
child profiles, or hats in the tracked tree.

The declarations use enforce mode and the ABI 4.0 interface. The main
profile's attachment determines which executed path receives the policy; a
filename alone does not cause loading. Includes are resolved by AppArmor's
configured include path, and `include if exists <local/...>` is optional.
The Makefile copies profiles and the Tor abstraction, while `make check`
copies the abstraction into a temporary include tree and relies on host
standard abstractions and tunables.

The SimpleX Chat relay profile covers the Debian updater's dedicated
`/usr/local/bin/simplex-chat-relay` copy, its SQLite state and temporary files
under `/var/opt/simplex-relay`, and optional previews under
`/var/www/relay-web-channels`. The Coturn profile covers Debian's
`/usr/bin/turnserver`, `/etc/turnserver.conf`, and the default SQLite database
and recommended TLS files under `/var/lib/turn`. Use the corresponding
`local/` override for site-specific paths.

Several rule groups deserve review during maintenance: Tor's abstraction grants
six capabilities and gives `obfsproxy` a `PUx` unconfined fallback; Tor
instance data is not owner-qualified. Radicale can read all paths matched by
`/etc/ssl/private/**`, has `dac_override`, and reads `/proc/**`. Fail2Ban has
`net_admin` and raw netlink access, and its shell/helper `ix` rules retain the
same profile. OpenDKIM has broad DAC capabilities and writable mail log trees.
These are descriptions of the checked-in rules, not claims that each grant is
required by every deployment.

The Perl sources have distinct roles:

- `enforce-complain-toggle.pl` snapshots names currently reported as enforce
  in securityfs, then runs `aa-complain`; `restore` reads the snapshot and
  runs `aa-enforce`. It backs up an existing state file, but a partial
  downgrade can leave the snapshot representing profiles not successfully
  switched.
- `merge-dupe-rules.pl` recursively scans regular files below its policy root
  and recognizes only a restricted, single-line path-rule subset. Dry-run is
  the default. `--apply` backs up and replaces changed files; the heuristic
  can canonicalize permission order and move intervening comment/blank lines
  after a merged rule, so inspect its plan before applying.
- `collect-apparmor-denials.pl` reads recent journal and audit records, filters AppArmor-related lines, and atomically writes a detailed report plus grouped summary under `/var/log/apparmor-denials`. It requires root and does not change policy or service state.
- `validate-agent-knowledge.pl` compares changed project paths with changed instruction
  files and checks basic structure and local Markdown links. It is a repository
  maintenance guard, not an AppArmor parser or semantic documentation review.

No `.pm` modules or `.t` tests are tracked. The Makefile does not generate
profile sources; installed files are copies of the tracked profiles and
abstraction.

Quick `Makefile` usage
- Install profiles, helpers, and systemd unit files (writes `/etc/apparmor.d`,
  the helper directory, and `$(SYSTEMD_UNIT_DIR)`; may run `dpkg-divert`; root
  normally required):

```sh
make install PREFIX=/usr DESTDIR=
```

- Run `make install-simplex` to install the SMP, XFTP, SimpleX Chat relay,
  Coturn and simplex-apache profiles and their local override stubs. This
  target reports profile copies and new local stubs. With diversions enabled,
  it checks each destination with `dpkg-query` and diverts package-owned paths
  before copying. Uninstall restores these diversions. The target also accepts `DESTDIR` and `APPARMOR_DIR`. Existing copies from
  earlier installations remain in place when you run `make install`.

- Load installed profiles. This target installs first and runs
  `unload-profiles`; it requires root and `apparmor_parser`:

```sh
make load
```

- Syntax-check profiles (treats parser warnings as errors; see the caveats
  below):

```sh
make check
```

- Remove files installed by this repository. This removes empty
  `local/<profile-file>` stubs but preserves non-empty overrides, and does not
  unload kernel policy:

```sh
make uninstall
```

- Show Makefile help:

```sh
make help
```

Other targets exist but are not part of the normal workflow:
`install-scripts` (helpers only; it does not install systemd units),
`unload-profiles` (best effort, using the installed files), `clean` (no-op),
and `test` (prints a placeholder; see the individual scripts under tests/).

Important variables
- `PREFIX`: prefix for helper scripts (default: `/usr`). The scripts go to
  `$(DESTDIR)$(PREFIX)/local/bin`, so `PREFIX=/usr/local` produces
  `/usr/local/local/bin`; set `BINDIR` explicitly if that is not intended.
  `PREFIX` does not affect profiles.
- `DESTDIR`: temporary installation root for packaging.
- `APPARMOR_DIR`: profile destination (default: `$(DESTDIR)/etc/apparmor.d`).
  Profiles are not hard-wired to `/etc` when this variable changes.
- `BINDIR`: helper script destination (default: `$(DESTDIR)$(PREFIX)/local/bin`).
  The installed service uses the absolute helper path with `DESTDIR` removed.
  Include the staging root in an explicit `BINDIR` when packaging. Use
  letters, digits, dots, underscores, plus signs and hyphens in runtime
  path components. Relative paths and systemd specifiers are rejected.
- `SYSTEMD_UNIT_DIR`: systemd unit destination (default:
  `$(DESTDIR)$(PREFIX)/lib/systemd/system`).
- `DIVERT`: use `dpkg-divert` to displace distro copies of the files listed in
  `DIVERT_FILES` (default: `yes`, or `no` when `DESTDIR` is set). With
  `DIVERT=no`, same-named distro files are overwritten without a backup.
- `DIVERT_DIR`: where diverted distro files are kept (default:
  `$(APPARMOR_DIR)/distrib`, a subdirectory the loader ignores). Cleanup is
  restricted to a normalized path under `APPARMOR_DIR`; still do not pass an
  untrusted path.
- `APPARMOR_PARSER`: command used for `make load` and `make check` (default:
  the bare `apparmor_parser`, resolved through `PATH`).

What `make install` does

On a live installation the default target installs and loads `usr.sbin.apache2`
unless disabled. A staged installation with `DESTDIR` only copies files.
Apache reads site rules from `local/usr.sbin.apache2-local-paths`; an existing
copy is preserved.

- Creates `$(APPARMOR_DIR)`, `$(APPARMOR_DIR)/abstractions/`,
  `$(APPARMOR_DIR)/local/`, `$(BINDIR)`, and `$(SYSTEMD_UNIT_DIR)`, then copies
  `abstractions/tor`.
- If diversion is enabled, diverts the entries in `DIVERT_FILES`
  (`usr.sbin.apache2`, `usr.bin.i2pd`, the distro-only `system_tor`, and `abstractions/tor`) with
  `dpkg-divert` into `$(DIVERT_DIR)` (default `/etc/apparmor.d/distrib`). This
  keeps `apt` upgrades from overwriting those files and preserves the
  originals. `system_tor` is not shipped by this repository; it is diverted
  because Debian's Tor packaging uses that file. The other profiles are copied
  without diversion, so a distro package that ships the same name can be
  overwritten.
- Copies the nine default profiles into `$(APPARMOR_DIR)`.
- Creates empty stub files in `$(APPARMOR_DIR)/local/` for each profile (if
  missing).
- Installs `enforce-complain-toggle`, `merge-dupe-rules`, and
  `collect-apparmor-denials` into `$(BINDIR)` (the `.pl` suffix is removed).
- Installs the collector service and timer under `$(SYSTEMD_UNIT_DIR)` (default
  `/usr/lib/systemd/system`). Installation does not reload systemd, enable the
  timer, or start either unit. After reviewing the unit, enable it separately
  with `systemctl daemon-reload` and
  `systemctl enable --now collect-apparmor-denials.timer`.
- Loads the enabled Apache profile on live installations. It aborts if a diversion or
  a copy fails; a missing profile is reported as `not found, skipping`.

`make uninstall` removes the repository files and the diversions (restoring
distro files when diversion is active). It removes `local/<profile-file>` only
when the file is empty, so non-empty site overrides are preserved; it still
does not unload kernel policy. For default diverted paths, uninstall requires
a matching local diversion before removing the installed file. A second
uninstall preserves the restored original. Conflicts and restoration errors
stop the operation. With `DIVERT=yes`, uninstall also requires `dpkg-divert`.
For installations made without diversions, use `DIVERT=no`. Diversions are skipped
when `DESTDIR` is set (packaging) unless `DIVERT=yes` is forced; set
`DIVERT=no` to disable them explicitly.

Debian's Tor packaging refers to a `system_tor` profile, which is why that
distro-only file is in `DIVERT_FILES`. Diverting the file does not unload an
already-loaded profile and does not create a profile named `system_tor`; the
shipped profile is named `tor` and attaches to `/usr/bin/tor` and
`/usr/sbin/tor`. After installation, check `aa-status` and the unit's
`AppArmorProfile=` setting; the exact result depends on the packaging and unit
version.

`make check` runs unprivileged: it compiles the profiles in a temporary
directory and treats parser warnings as errors (`--Werror`). It is not
self-contained: it uses the host's `abi/4.0`, `tunables/global`, and standard
abstractions, copies only `abstractions/tor`, and creates empty `local/` stubs
instead of using real overrides. Each parser invocation is checked, so the
target stops at the first rejected profile.

Notes
- `make load` installs first, unloads the installed files, then invokes
  `apparmor_parser` with the configured flags. It requires root, errors if the
  parser is not installed, and stops at the first missing default profile or parser failure. Optional SimpleX profiles
  are loaded when their installed files exist.
- `make test` is a placeholder that prints `No automated tests defined`; it is
  not an AppArmor policy test suite. The agent validator has contract tests and
  a manual GitHub Actions validation workflow. `make check` is the policy syntax gate.
- To run the repository knowledge check locally, use
  `perl scripts/validate-agent-knowledge.pl --scope worktree`. For a
  committed range, provide both `--base` and `--head`. The shared contract
  checks change coverage, instruction structure, local references, and
  configured rules; review warnings for semantic relevance.
- All profiles use `abi <abi/4.0>`; older parsers may fail to load them or may
  warn under `--Werror`. `@{system_share_dirs}` also depends on the host
  tunables.
- Use `local/<profile-file>` (for example `local/usr.sbin.tor`) to add
  site-specific adjustments. `make uninstall` preserves non-empty overrides but
  removes empty stubs; keep an external backup anyway.
- Profile names differ from file names: `usr.sbin.tor` declares `tor`, and
  `aa-status`/`aa-complain` use the profile name or file path accordingly. A
  disabled profile is not loaded; `aa-disable` disables the whole file.
- To debug denials, switch a profile to `complain` (for example
  `sudo aa-complain /etc/apparmor.d/usr.sbin.tor`), exercise the service, and
  check `journalctl -g apparmor` (or `ausearch`). Restore enforce mode
  afterward.

Contributing
- Report issues or submit patches via pull requests.
- Agent instructions are in `AGENTS.md`; task procedures are in
  `.agents/skills/`.

License
- ISC. See the `LICENSE` file in this directory; preserve the copyright and
  permission notice.

### Apache for SimpleX

On VPS3, the Apache unit selects the named `simplex-apache` profile through
`AppArmorProfile=simplex-apache`. The profile covers the dedicated Apache
configuration in `/etc/simplex-web`, its TLS certificate and key, ACME
challenges, published SMP and XFTP pages, and public relay previews. The site
publisher and Certbot write separately under their own execution contexts.
The named profile can coexist with Apache instances serving other sites.
For a selective update, compile and replace the named profile individually
to avoid unloading unrelated policy.
