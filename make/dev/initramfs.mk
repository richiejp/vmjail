$(DEV_INITRAMFS): make/dev/initramfs.mk $(DEV_UROOT) $(DEV_CRUN) $(DEV_AGENT) | dev-prereqs
	@echo "[dev] initramfs"
	@set -euo pipefail; \
	command -v go >/dev/null || { echo "go unavailable; reload the Nix dev shell" >&2; exit 1; }; \
	for input in u-root crun vmjail-agent; do \
		test -x "$(DEV_ARTIFACT_DIR)/$$input" || { echo "missing prerequisite $(DEV_ARTIFACT_DIR)/$$input" >&2; exit 1; }; \
	done; \
	temporary="$@.tmp.$$$$"; \
	trap 'rm -f "$$temporary"' EXIT; \
	( \
		cd third_party/u-root; \
		GOROOT=$$(go env GOROOT) "$(CURDIR)/$(DEV_UROOT)" \
			-o "$(CURDIR)/$$temporary" \
			-defaultsh="" \
			-base=/dev/null \
			-files "$(CURDIR)/$(DEV_AGENT):bin/vmjail-agent" \
			-files "$(CURDIR)/$(DEV_CRUN):bin/crun" \
			-uinitcmd=/bin/vmjail-agent \
			./cmds/core/init; \
	); \
	if test -f "$@" && cmp -s "$$temporary" "$@"; then \
		rm -f "$$temporary"; \
	else \
		chmod 0644 "$$temporary"; \
		mv -f "$$temporary" "$@"; \
	fi; \
	trap - EXIT

dev-initramfs: $(DEV_INITRAMFS)
