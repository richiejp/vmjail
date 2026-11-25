DEV_KERNEL_SOURCE_DIR := $(CURDIR)/third_party/linux
DEV_KERNEL_BUILD_DIR := $(CURDIR)/$(DEV_DIR)/linux
DEV_KERNEL_CONFIG := $(DEV_KERNEL_BUILD_DIR)/.config
DEV_KERNEL_CONFIG_INPUTS := \
	$(DEV_KERNEL_SOURCE_DIR)/kernel/configs/tiny.config \
	$(DEV_KERNEL_SOURCE_DIR)/arch/x86/configs/tiny.config \
	$(DEV_KERNEL_SOURCE_DIR)/kernel/configs/kvm_guest.config \
	$(CURDIR)/third_party/kernel-config/microvm-base.config \
	$(CURDIR)/third_party/kernel-config/vmjail.config \
	$(CURDIR)/third_party/kernel-config/microvm-hardening.config

# Git hooks can export a superproject-relative GIT_INDEX_FILE. Clear it before
# entering the Linux submodule, whose .git is a gitfile, so setlocalversion uses
# the submodule's own index.
$(DEV_KERNEL_CONFIG): SHELL := bash
$(DEV_KERNEL_CONFIG): $(DEV_KERNEL_CONFIG_INPUTS)
	@echo "[dev] kernel config"
	@set -euo pipefail; \
	for command in make clang ld.lld llvm-ar llvm-nm llvm-strip llvm-objcopy llvm-objdump llvm-readelf gcc; do \
		command -v "$$command" >/dev/null || { echo "$$command unavailable; reload the Nix dev shell" >&2; exit 1; }; \
	done; \
	mkdir -p "$(DEV_KERNEL_BUILD_DIR)"; \
	make_tools=( \
		ARCH=x86 \
		CC=clang LD=ld.lld AR=llvm-ar NM=llvm-nm STRIP=llvm-strip \
		OBJCOPY=llvm-objcopy OBJDUMP=llvm-objdump READELF=llvm-readelf \
		HOSTCC=gcc \
	); \
	unset GIT_INDEX_FILE; \
	export NIX_HARDENING_ENABLE=; \
	make -C "$(DEV_KERNEL_SOURCE_DIR)" O="$(DEV_KERNEL_BUILD_DIR)" "$${make_tools[@]}" tinyconfig; \
	"$(DEV_KERNEL_SOURCE_DIR)/scripts/kconfig/merge_config.sh" -m -O "$(DEV_KERNEL_BUILD_DIR)" \
		"$(DEV_KERNEL_CONFIG)" \
		"$(DEV_KERNEL_SOURCE_DIR)/kernel/configs/kvm_guest.config" \
		"$(CURDIR)/third_party/kernel-config/microvm-base.config" \
		"$(CURDIR)/third_party/kernel-config/vmjail.config" \
		"$(CURDIR)/third_party/kernel-config/microvm-hardening.config"; \
	make -C "$(DEV_KERNEL_SOURCE_DIR)" O="$(DEV_KERNEL_BUILD_DIR)" "$${make_tools[@]}" olddefconfig

$(DEV_KERNEL): FORCE $(DEV_KERNEL_CONFIG) | dev-prereqs
	@echo "[dev] kernel"
	@set -euo pipefail; \
	for command in make clang ld.lld llvm-ar llvm-nm llvm-strip llvm-objcopy \
		llvm-objdump llvm-readelf gcc kconfig-verify; do \
		command -v "$$command" >/dev/null || { echo "$$command unavailable; reload the Nix dev shell" >&2; exit 1; }; \
	done; \
	make_tools=( \
		ARCH=x86 \
		CC=clang LD=ld.lld AR=llvm-ar NM=llvm-nm STRIP=llvm-strip \
		OBJCOPY=llvm-objcopy OBJDUMP=llvm-objdump READELF=llvm-readelf \
		HOSTCC=gcc \
	); \
	unset GIT_INDEX_FILE; \
	export NIX_HARDENING_ENABLE=; \
	make -C "$(DEV_KERNEL_SOURCE_DIR)" O="$(DEV_KERNEL_BUILD_DIR)" "$${make_tools[@]}" \
		-j"$(VMJAIL_BUILD_JOBS)" vmlinux; \
	kconfig-verify "$(DEV_KERNEL_CONFIG)" \
		"$(CURDIR)/third_party/kernel-config/microvm-base.config" \
		"$(CURDIR)/third_party/kernel-config/vmjail.config" \
		"$(CURDIR)/third_party/kernel-config/microvm-hardening.config"; \
	temporary="$@.tmp.$$$$"; \
	trap 'rm -f "$$temporary"' EXIT; \
	llvm-objcopy -R .comment -S "$(DEV_KERNEL_BUILD_DIR)/vmlinux" "$$temporary"; \
	llvm-readelf -n "$$temporary" | grep 'Xen.*0x00000012' >/dev/null; \
	llvm-readelf -S "$$temporary" | grep '\.BTF ' >/dev/null; \
	if test -f "$@" && cmp -s "$$temporary" "$@"; then \
		rm -f "$$temporary"; \
	else \
		chmod 0644 "$$temporary"; \
		mv -f "$$temporary" "$@"; \
	fi; \
	trap - EXIT

dev-kernel: $(DEV_KERNEL)
