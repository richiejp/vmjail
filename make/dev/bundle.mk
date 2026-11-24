$(DEV_BUNDLE): FORCE $(DEV_VMM) $(DEV_KERNEL) $(DEV_INITRAMFS) $(DEV_VIRTIOFSD) | dev-prereqs
	@echo "[dev] bundled vmjail"
	@set -euo pipefail; \
	command -v go >/dev/null || { echo "go unavailable; reload the Nix dev shell" >&2; exit 1; }; \
	for input in cloud-hypervisor vmlinux initramfs.cpio virtiofsd; do \
		test -r "$(DEV_ARTIFACT_DIR)/$$input" || { echo "missing prerequisite $(DEV_ARTIFACT_DIR)/$$input" >&2; exit 1; }; \
	done; \
	stage="$(DEV_DIR)/bundle/source"; \
	new_stage="$(DEV_DIR)/bundle/source.tmp.$$$$"; \
	temporary="$@.tmp.$$$$"; \
	trap 'rm -rf "$$new_stage"; rm -f "$$temporary"' EXIT; \
	mkdir -p "$$new_stage" "$(DEV_CURRENT_DIR)"; \
	cp -a --reflink=auto cmd internal go.mod go.sum "$$new_stage/"; \
	cp --reflink=auto "$(DEV_VMM)" "$$new_stage/internal/bundled/assets/cloud-hypervisor"; \
	cp --reflink=auto "$(DEV_KERNEL)" "$$new_stage/internal/bundled/assets/vmlinux"; \
	cp --reflink=auto "$(DEV_INITRAMFS)" "$$new_stage/internal/bundled/assets/initramfs.cpio"; \
	cp --reflink=auto "$(DEV_VIRTIOFSD)" "$$new_stage/internal/bundled/assets/virtiofsd"; \
	rm -rf "$$stage"; \
	mv "$$new_stage" "$$stage"; \
	( cd "$$stage"; CGO_ENABLED=0 go build -ldflags '-s -w $(LDFLAGS)' -o "$(CURDIR)/$$temporary" ./cmd/vmjail ); \
	if test -f "$@" && cmp -s "$$temporary" "$@"; then \
		rm -f "$$temporary"; \
	else \
		chmod 0755 "$$temporary"; \
		mv -f "$$temporary" "$@"; \
	fi; \
	trap - EXIT

dev-bundle: $(DEV_BUNDLE)
