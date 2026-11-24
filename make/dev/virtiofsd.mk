$(DEV_VIRTIOFSD): FORCE | dev-prereqs
	@echo "[dev] virtiofsd"
	@set -euo pipefail; \
	for command in cargo "$(VMJAIL_STATIC_CC)"; do \
		command -v "$$command" >/dev/null || { echo "$$command unavailable; reload the Nix dev shell" >&2; exit 1; }; \
	done; \
	: "$${CARGO_BUILD_TARGET:?CARGO_BUILD_TARGET unset; reload the Nix dev shell}"; \
	: "$${VMJAIL_STATIC_CC:?VMJAIL_STATIC_CC unset; reload the Nix dev shell}"; \
	: "$${VMJAIL_LIBCAPNG_LIB:?VMJAIL_LIBCAPNG_LIB unset; reload the Nix dev shell}"; \
	: "$${VMJAIL_LIBSECCOMP_LIB:?VMJAIL_LIBSECCOMP_LIB unset; reload the Nix dev shell}"; \
	target_dir="$(DEV_DIR)/cargo/virtiofsd"; \
	( \
		cd third_party/virtiofsd; \
		env -u NIX_CFLAGS_COMPILE -u NIX_CFLAGS_COMPILE_FOR_TARGET \
			-u NIX_LDFLAGS -u NIX_LDFLAGS_FOR_TARGET \
			CC="$$VMJAIL_STATIC_CC" \
			CC_x86_64_unknown_linux_musl="$$VMJAIL_STATIC_CC" \
			CARGO_TARGET_X86_64_UNKNOWN_LINUX_MUSL_LINKER="$$VMJAIL_STATIC_CC" \
			CARGO_TARGET_DIR="$(CURDIR)/$$target_dir" \
			LIBCAPNG_LINK_TYPE=static \
			LIBCAPNG_LIB_PATH="$$VMJAIL_LIBCAPNG_LIB" \
			LIBSECCOMP_LINK_TYPE=static \
			LIBSECCOMP_LIB_PATH="$$VMJAIL_LIBSECCOMP_LIB" \
			cargo build --locked --release; \
	); \
	temporary="$@.tmp.$$$$"; \
	trap 'rm -f "$$temporary"' EXIT; \
	cp --reflink=auto "$$target_dir/$$CARGO_BUILD_TARGET/release/virtiofsd" "$$temporary"; \
	if test -f "$@" && cmp -s "$$temporary" "$@"; then \
		rm -f "$$temporary"; \
	else \
		chmod 0755 "$$temporary"; \
		mv -f "$$temporary" "$@"; \
	fi; \
	trap - EXIT

dev-virtiofsd: $(DEV_VIRTIOFSD)
