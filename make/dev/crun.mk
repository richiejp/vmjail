DEV_CRUN_SOURCE_DIR := $(CURDIR)/third_party/crun
DEV_CRUN_BUILD_DIR := $(CURDIR)/$(DEV_DIR)/crun/build
DEV_CRUN_CONFIG_ARGS := $(CURDIR)/$(DEV_DIR)/crun/configure.args
DEV_CRUN_MAKEFILE := $(DEV_CRUN_BUILD_DIR)/Makefile

DEV_CRUN_AUTORECONF_INPUTS := \
	$(DEV_CRUN_SOURCE_DIR)/configure.ac \
	$(DEV_CRUN_SOURCE_DIR)/Makefile.am \
	$(DEV_CRUN_SOURCE_DIR)/build-aux/git-version-gen \
	$(DEV_CRUN_SOURCE_DIR)/m4/ax_lua.m4 \
	$(DEV_CRUN_SOURCE_DIR)/libocispec/configure.ac \
	$(DEV_CRUN_SOURCE_DIR)/libocispec/Makefile.am \
	$(DEV_CRUN_SOURCE_DIR)/libocispec/yajl/configure.ac \
	$(DEV_CRUN_SOURCE_DIR)/libocispec/yajl/Makefile.am

DEV_CRUN_CONFIGURE_OUTPUTS := \
	$(DEV_CRUN_SOURCE_DIR)/configure \
	$(DEV_CRUN_SOURCE_DIR)/libocispec/configure \
	$(DEV_CRUN_SOURCE_DIR)/libocispec/yajl/configure

$(DEV_CRUN_CONFIGURE_OUTPUTS): SHELL := bash

# crun and its nested submodules ignore these generated files, so Autotools can
# bootstrap directly in the vendored checkout without dirtying Git.
$(DEV_CRUN_CONFIGURE_OUTPUTS) &: $(DEV_CRUN_AUTORECONF_INPUTS) | dev-prereqs
	@echo "[dev] crun autoreconf"
	@cd "$(DEV_CRUN_SOURCE_DIR)" && autoreconf -fi

$(DEV_CRUN): FORCE $(DEV_CRUN_CONFIGURE_OUTPUTS) | dev-prereqs
	@echo "[dev] crun"
	@set -euo pipefail; \
	export PYTHONDONTWRITEBYTECODE=1; \
	mkdir -p "$(CURDIR)/$(DEV_DIR)/crun"; \
	config_temporary="$(DEV_CRUN_CONFIG_ARGS).tmp.$$$$"; \
	artifact_temporary="$@.tmp.$$$$"; \
	trap 'rm -f "$$config_temporary" "$$artifact_temporary"' EXIT; \
	static_cflags=$$(pkg-config --cflags libcap libseccomp yajl); \
	static_libs=$$(pkg-config --libs --static libcap libseccomp yajl); \
	{ \
		printf 'FORMAT=%s\n' vmjail-crun-config-v2; \
		printf 'SOURCE_DIR=%s\n' "$(DEV_CRUN_SOURCE_DIR)"; \
		printf 'CC=%s\n' "$$VMJAIL_STATIC_CC"; \
		printf 'CFLAGS=%s\n' "$${CFLAGS-} -Wno-error=incompatible-pointer-types"; \
		printf 'CPPFLAGS=%s\n' "$${CPPFLAGS-} -I$$VMJAIL_ARGP_INCLUDE $$static_cflags"; \
		printf 'LDFLAGS=%s\n' "$${LDFLAGS-} -L$$VMJAIL_ARGP_LIB -static"; \
		printf 'LIBS=%s\n' "$${LIBS-} $$static_libs -largp"; \
		printf '%s\n' --disable-systemd --disable-criu --disable-shared \
			--enable-static --enable-embedded-yajl --disable-dl; \
	} >"$$config_temporary"; \
	if ! test -f "$(DEV_CRUN_MAKEFILE)" || \
		! test -f "$(DEV_CRUN_CONFIG_ARGS)" || \
		test "$(DEV_CRUN_SOURCE_DIR)/configure" -nt "$(DEV_CRUN_MAKEFILE)" || \
		! cmp -s "$$config_temporary" "$(DEV_CRUN_CONFIG_ARGS)"; then \
		echo "[dev] crun configure"; \
		rm -rf "$(DEV_CRUN_BUILD_DIR)"; \
		mkdir -p "$(DEV_CRUN_BUILD_DIR)"; \
		mv -f "$$config_temporary" "$(DEV_CRUN_CONFIG_ARGS)"; \
		cd "$(DEV_CRUN_BUILD_DIR)"; \
		CC="$$VMJAIL_STATIC_CC" \
			CFLAGS="$${CFLAGS-} -Wno-error=incompatible-pointer-types" \
			CPPFLAGS="$${CPPFLAGS-} -I$$VMJAIL_ARGP_INCLUDE $$static_cflags" \
			LDFLAGS="$${LDFLAGS-} -L$$VMJAIL_ARGP_LIB -static" \
			LIBS="$${LIBS-} $$static_libs -largp" \
			CRUN_LDFLAGS=-all-static \
			"$(DEV_CRUN_SOURCE_DIR)/configure" \
			--disable-systemd --disable-criu --disable-shared --enable-static \
			--enable-embedded-yajl --disable-dl; \
		( \
			cd "$(DEV_CRUN_BUILD_DIR)/libocispec/yajl"; \
			CC="$$VMJAIL_STATIC_CC" \
				CFLAGS="$${CFLAGS-} -Wno-error=incompatible-pointer-types" \
				LDFLAGS="$${LDFLAGS-} -static" \
				"$(DEV_CRUN_SOURCE_DIR)/libocispec/yajl/configure" \
				--disable-shared --enable-static; \
		); \
		cd "$(CURDIR)"; \
	else \
		rm -f "$$config_temporary"; \
	fi; \
	make -C "$(DEV_CRUN_BUILD_DIR)/libocispec/yajl" -j"$(VMJAIL_BUILD_JOBS)" libyajl.la; \
	make -C "$(DEV_CRUN_BUILD_DIR)/libocispec" -j"$(VMJAIL_BUILD_JOBS)" libocispec.la; \
	make -C "$(DEV_CRUN_BUILD_DIR)" git-version.h; \
	make -C "$(DEV_CRUN_BUILD_DIR)" -j"$(VMJAIL_BUILD_JOBS)" crun; \
	cp --reflink=auto "$(DEV_CRUN_BUILD_DIR)/crun" "$$artifact_temporary"; \
	if test -f "$@" && cmp -s "$$artifact_temporary" "$@"; then \
		rm -f "$$artifact_temporary"; \
	else \
		chmod 0755 "$$artifact_temporary"; \
		mv -f "$$artifact_temporary" "$@"; \
	fi; \
	trap - EXIT

dev-crun: $(DEV_CRUN)
