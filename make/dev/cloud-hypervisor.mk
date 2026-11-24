$(DEV_VMM): FORCE | dev-prereqs
	@echo "[dev] cloud-hypervisor"
	@set -euo pipefail; \
	for command in cargo "$(VMJAIL_STATIC_CC)"; do \
		command -v "$$command" >/dev/null || { echo "$$command unavailable; reload the Nix dev shell" >&2; exit 1; }; \
	done; \
	: "$${CARGO_BUILD_TARGET:?CARGO_BUILD_TARGET unset; reload the Nix dev shell}"; \
	: "$${VMJAIL_STATIC_CC:?VMJAIL_STATIC_CC unset; reload the Nix dev shell}"; \
	target_dir="$(DEV_DIR)/cargo/cloud-hypervisor"; \
	( \
		cd third_party/cloud-hypervisor; \
		env -u NIX_CFLAGS_COMPILE -u NIX_CFLAGS_COMPILE_FOR_TARGET \
			-u NIX_LDFLAGS -u NIX_LDFLAGS_FOR_TARGET \
			CC="$$VMJAIL_STATIC_CC" \
			CC_x86_64_unknown_linux_musl="$$VMJAIL_STATIC_CC" \
			CARGO_TARGET_X86_64_UNKNOWN_LINUX_MUSL_LINKER="$$VMJAIL_STATIC_CC" \
			CARGO_TARGET_DIR="$(CURDIR)/$$target_dir" \
			cargo build --locked --release --bin cloud-hypervisor --bin ch-remote; \
	); \
	temporary="$@.tmp.$$$$"; \
	trap 'rm -f "$$temporary"' EXIT; \
	cp --reflink=auto "$$target_dir/$$CARGO_BUILD_TARGET/release/cloud-hypervisor" "$$temporary"; \
	if test -f "$@" && cmp -s "$$temporary" "$@"; then \
		rm -f "$$temporary"; \
	else \
		chmod 0755 "$$temporary"; \
		mv -f "$$temporary" "$@"; \
	fi; \
	trap - EXIT

dev-vmm: $(DEV_VMM)
