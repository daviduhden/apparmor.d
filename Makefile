# Install AppArmor abstractions, profiles, and the helper scripts, then
# optionally load them. Copies the tor abstraction and service profiles into
# /etc/apparmor.d (respecting DESTDIR), diverts distro copies of files we
# replace with dpkg-divert, installs the helper scripts under
# $(PREFIX)/local/bin, and provides 'make load' and 'make check'
# (warnings treated as errors) via apparmor_parser.
#
# See the LICENSE file at the top of the project tree for copyright
# and license details.

PREFIX ?= /usr
DESTDIR ?=
INSTALL ?= install
# Install profiles under /etc/apparmor.d (respect DESTDIR when set)
APPARMOR_DIR ?= $(DESTDIR)/etc/apparmor.d
# Helper scripts go to $(PREFIX)/local/bin under DESTDIR (default /usr/local/bin)
BINDIR ?= $(DESTDIR)$(PREFIX)/local/bin
# systemd units are installed but never enabled or started by this Makefile.
SYSTEMD_UNIT_DIR ?= $(DESTDIR)$(PREFIX)/lib/systemd/system
APPARMOR_PARSER ?= apparmor_parser
APPARMOR_FLAGS ?= -r -T -W
# -Q: compile without loading into the kernel; -K: do not read/write the cache.
# --Werror makes the syntax check fail on parser warnings, as documented.
APPARMOR_CHECK_FLAGS ?= -Q -K --Werror
ABSTRACTIONS_DIR := $(APPARMOR_DIR)/abstractions
ABSTRACTIONS := abstractions/tor
DEFAULT_PROFILES := usr.sbin.apache2 usr.sbin.tor usr.bin.i2pd usr.bin.monerod usr.bin.monero-lws-daemon usr.bin.radicale usr.sbin.opendkim usr.bin.xd-torrent usr.bin.fail2ban-server
SIMPLEX_PROFILES := usr.local.bin.smp-server usr.local.bin.xftp-server usr.local.bin.simplex-chat-relay usr.bin.turnserver simplex-apache
PROFILES := $(DEFAULT_PROFILES) $(SIMPLEX_PROFILES)
APACHE_PATHS := local/usr.sbin.apache2-local-paths
INFO := ==>
SCRIPTS := scripts/enforce-complain-toggle.pl scripts/merge-dupe-rules.pl scripts/collect-apparmor-denials.pl
SYSTEMD_UNITS := systemd/collect-apparmor-denials.service systemd/collect-apparmor-denials.timer

# Files under /etc/apparmor.d that are also shipped by Debian packages
# (i2pd -> usr.bin.i2pd, tor -> system_tor and abstractions/tor). Instead of
# overwriting or deleting the distro copies, we rename them with dpkg-divert
# into DIVERT_DIR and install ours in the canonical location. This keeps apt
# upgrades from clobbering the shipped profiles and preserves the originals
# so they can be restored by 'make uninstall'.
#
# DIVERT_DIR must be a subdirectory of APPARMOR_DIR: the AppArmor loader
# scans only the top level of /etc/apparmor.d (subdirectories are skipped),
# so the diverted copies are never loaded.
DIVERT ?= $(if $(DESTDIR),no,yes)
DIVERT_FILES := usr.sbin.apache2 usr.bin.i2pd system_tor abstractions/tor
DIVERT_DIR ?= $(APPARMOR_DIR)/distrib
# Only clean DIVERT_DIR when its normalized path is under APPARMOR_DIR.
APPARMOR_DIR_ABS := $(abspath $(APPARMOR_DIR))
DIVERT_DIR_ABS := $(abspath $(DIVERT_DIR))
DIVERT_DIR_SAFE := $(if $(APPARMOR_DIR_ABS),$(filter $(APPARMOR_DIR_ABS)/%,$(DIVERT_DIR_ABS)))
DPKG_DIVERT ?= dpkg-divert
DPKG_QUERY ?= dpkg-query

.PHONY: all clean install install-simplex install-scripts help unload-profiles uninstall load check test

all: install

clean:
	@echo "$(INFO) Nothing to clean"

# Copy the selected profiles and create missing site override stubs.
define install_profiles
@set -e; $(INSTALL) -d "$(APPARMOR_DIR)/local"; \
for profile in $(1); do \
  if [ ! -f "$$profile" ]; then echo "$(INFO) Warning: profile $$profile not found, skipping"; continue; fi; \
  echo "$(INFO) Installing profile $$profile -> $(APPARMOR_DIR)/$$profile"; \
  $(INSTALL) -m 0644 "$$profile" "$(APPARMOR_DIR)/$$profile"; \
  stub="$(APPARMOR_DIR)/local/$$profile"; \
  if [ ! -e "$$stub" ]; then echo "$(INFO) Creating local override $$stub"; $(INSTALL) -m 0644 /dev/null "$$stub"; fi; \
done
endef

define divert_profiles
@if [ "$(DIVERT)" = yes ] && command -v "$(DPKG_DIVERT)" >/dev/null; then \
  for f in $(1); do \
    sh scripts/simplex-profile-diversion.sh add "$(APPARMOR_DIR)/$$f" "$(DIVERT_DIR)/$$f" "$(DPKG_DIVERT)" "$(DPKG_QUERY)" $(2) || exit 1; \
  done; \
else echo "$(INFO) dpkg-divert disabled or unavailable; distro profiles not diverted"; fi
endef

define install_default_profiles
@for f in $(ABSTRACTIONS); do dest=$(ABSTRACTIONS_DIR)/$${f#abstractions/}; [ -f $$f ] && { echo "$(INFO) Installing abstraction $$f -> $$dest"; $(INSTALL) -d $$(dirname $$dest); $(INSTALL) -m 0644 $$f $$dest || exit 1; } || echo "$(INFO) Warning: abstraction $$f not found, skipping"; done
@$(INSTALL) -d "$(APPARMOR_DIR)/apache2.d"
@test -f "$(APPARMOR_DIR)/$(APACHE_PATHS)" || $(INSTALL) -m 0644 "$(APACHE_PATHS)" "$(APPARMOR_DIR)/$(APACHE_PATHS)"
$(call install_profiles,$(DEFAULT_PROFILES))
endef

define install_helpers
@$(INSTALL) -d $(BINDIR) && for s in $(SCRIPTS); do if [ -f $$s ]; then name=$$(basename $$s .pl); dest=$(BINDIR)/$$name; echo "$(INFO) Installing script $$s -> $$dest"; $(INSTALL) -m 0755 $$s $$dest || exit 1; else echo "$(INFO) Warning: script $$s not found, skipping"; fi; done && echo "$(INFO) Scripts installed"
endef

install:
	@sh scripts/render-collector-service.sh "$(BINDIR)" "$(DESTDIR)" >/dev/null
	@$(INSTALL) -d "$(APPARMOR_DIR)" "$(ABSTRACTIONS_DIR)" "$(BINDIR)" "$(SYSTEMD_UNIT_DIR)" "$(APPARMOR_DIR)/local"
	$(call divert_profiles,$(DIVERT_FILES),default)
	$(install_default_profiles)
ifeq ($(strip $(DESTDIR)),)
	@if [ ! -e "$(APPARMOR_DIR)/disable/usr.sbin.apache2" ]; then $(APPARMOR_PARSER) $(APPARMOR_FLAGS) "$(APPARMOR_DIR)/usr.sbin.apache2"; fi
endif
	$(install_helpers)
	@set -e; unit=$$(mktemp); trap 'rm -f "$$unit"' EXIT; \
	sh scripts/render-collector-service.sh "$(BINDIR)" "$(DESTDIR)" >"$$unit"; \
	$(INSTALL) -m 0644 "$$unit" "$(SYSTEMD_UNIT_DIR)/collect-apparmor-denials.service"; \
	$(INSTALL) -m 0644 systemd/collect-apparmor-denials.timer "$(SYSTEMD_UNIT_DIR)/collect-apparmor-denials.timer"
	@echo "$(INFO) Install complete"

install-simplex:
	@echo "$(INFO) Installing SimpleX profiles into $(APPARMOR_DIR)"
	$(call divert_profiles,$(SIMPLEX_PROFILES),optional)
	$(call install_profiles,$(SIMPLEX_PROFILES))
	@echo "$(INFO) SimpleX install complete"

install-scripts:
	$(install_helpers)

help:
	@printf "$(INFO) Usage: make [target] [VARIABLE=value]\n\nTargets:\n  all                Install abstractions, profiles and helper scripts\n  install            Install abstractions, profiles and helper scripts\n  install-simplex    Install the five SimpleX deployment profiles and local stubs\n  install-scripts    Install helper scripts only\n  load               Install and load profiles using $(APPARMOR_PARSER)\n  check              Syntax-check profiles (warnings treated as errors)\n  unload-profiles    Unload installed profiles by file\n  uninstall          Remove installed profiles, empty stubs, scripts and systemd units\n  clean              No-op clean target\n  test               Placeholder for tests\n  help               Show this help\n\nVariables:\n  PREFIX             Install prefix (default: $(PREFIX))\n  DESTDIR            Destination directory (default empty)\n  APPARMOR_PARSER    Path to apparmor_parser (default: $(APPARMOR_PARSER))\n  APPARMOR_FLAGS     Flags for loading profiles (default: '$(APPARMOR_FLAGS)')\n  APPARMOR_CHECK_FLAGS Flags for checking profiles (default: '$(APPARMOR_CHECK_FLAGS)')\n  BINDIR             Directory for helper scripts (default: $(BINDIR))\n  SYSTEMD_UNIT_DIR   Directory for systemd units (default: $(SYSTEMD_UNIT_DIR))\n  DIVERT             Redirect distro profiles with dpkg-divert (default: $(DIVERT))\n  DIVERT_DIR         Directory holding diverted distro files (default: $(DIVERT_DIR))\n"

unload-profiles:
	@command -v $(APPARMOR_PARSER) >/dev/null || { echo "$(INFO) apparmor_parser not found"; exit 1; }; for f in $(PROFILES); do src=$(APPARMOR_DIR)/$$f; if [ -f $$src ]; then echo "$(INFO) Unloading $$src"; $(APPARMOR_PARSER) -R $$src >/dev/null 2>&1 || echo "$(INFO) Warning: could not unload $$src"; else echo "$(INFO) Skipping missing profile $$src"; fi; done

# Check for package management support before removing even the helpers.
define require_diversion_tool
@if [ "$(DIVERT)" = yes ] && ! command -v "$(DPKG_DIVERT)" >/dev/null; then \
  echo "$(INFO) Cannot verify diversions without $(DPKG_DIVERT)" >&2; exit 1; \
fi
endef

define remove_helpers_and_apache_paths
@if cmp -s "$(APACHE_PATHS)" "$(APPARMOR_DIR)/$(APACHE_PATHS)"; then unlink "$(APPARMOR_DIR)/$(APACHE_PATHS)"; fi
@set -e; for s in $(SCRIPTS); do name=$$(basename "$$s" .pl); rm -f "$(BINDIR)/$$name"; done; \
for u in $(SYSTEMD_UNITS); do rm -f "$(SYSTEMD_UNIT_DIR)/$${u##*/}"; done
endef

define remove_profiles
@set -e; divert="$(DIVERT)"; \
for f in $(PROFILES) $(ABSTRACTIONS) system_tor; do \
  case " $(DIVERT_FILES) " in *" $$f "*) mode=default ;; *) mode=plain ;; esac; \
  case " $(SIMPLEX_PROFILES) " in *" $$f "*) mode=optional ;; esac; \
  if [ "$$f" = system_tor ]; then mode=distro-only; fi; \
  if [ "$$divert" = yes ] && [ "$$mode" != plain ]; then \
    sh scripts/simplex-profile-diversion.sh remove "$(APPARMOR_DIR)/$$f" "$(DIVERT_DIR)/$$f" "$(DPKG_DIVERT)" "$(DPKG_QUERY)" "$$mode"; \
  elif [ "$$mode" != distro-only ]; then rm -f "$(APPARMOR_DIR)/$$f"; fi; \
  case " $(PROFILES) " in *" $$f "*) \
    stub="$(APPARMOR_DIR)/local/$$f"; \
    if [ -f "$$stub" ] && [ ! -s "$$stub" ]; then rm -f "$$stub"; fi ;; \
  esac; \
done; \
if [ "$$divert" = yes ] && [ -n "$(DIVERT_DIR_SAFE)" ] && [ -d "$(DIVERT_DIR)" ]; then \
  find "$(DIVERT_DIR)" -depth -type d -empty -delete; \
fi
endef

uninstall:
	$(require_diversion_tool)
	$(remove_helpers_and_apache_paths)
	$(remove_profiles)
	@rmdir --ignore-fail-on-non-empty $(APPARMOR_DIR)/local $(ABSTRACTIONS_DIR) 2>/dev/null || true; echo "$(INFO) Uninstall complete"

load: install unload-profiles
	@command -v $(APPARMOR_PARSER) >/dev/null || { echo "$(INFO) apparmor_parser not found"; exit 1; }; for f in $(DEFAULT_PROFILES) $(foreach p,$(SIMPLEX_PROFILES),$(if $(wildcard $(APPARMOR_DIR)/$(p)),$(p))); do src=$(APPARMOR_DIR)/$$f; if [ -f $$src ]; then [ ! -e "$(APPARMOR_DIR)/disable/$$f" ] || continue; echo "$(INFO) Loading $$src"; $(APPARMOR_PARSER) $(APPARMOR_FLAGS) $$src || exit 1; else echo "$(INFO) Missing profile $$src"; exit 1; fi; done

check:
	@command -v $(APPARMOR_PARSER) >/dev/null || { echo "$(INFO) apparmor_parser not found"; exit 1; }; tmp=$$(mktemp -d /tmp/apparmor-check.XXXXXX) && trap 'rm -rf $$tmp' EXIT INT TERM && $(INSTALL) -d $$tmp/abstractions $$tmp/local $$tmp/apache2.d && cp "$(APACHE_PATHS)" "$$tmp/$(APACHE_PATHS)" && { [ ! -f abstractions/tor ] || cp abstractions/tor $$tmp/abstractions/; } && for f in $(PROFILES); do $(INSTALL) -d $$(dirname $$tmp/$$f); $(INSTALL) -m 0644 $$f $$tmp/$$f; touch $$tmp/local/$$f; done && for f in $(PROFILES); do src=$$tmp/$$f; echo "$(INFO) Syntax check $$src"; $(APPARMOR_PARSER) $(APPARMOR_CHECK_FLAGS) -I $$tmp $$src || exit 1; done

test:
	@echo "$(INFO) No automated tests defined"
