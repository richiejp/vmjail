# Shared settings for the native component build fragments.

VMJAIL_BUILD_JOBS ?= $(shell nproc)

DEV_COMPONENT_ARTIFACTS := \
	$(DEV_KERNEL) \
	$(DEV_VMM) \
	$(DEV_VIRTIOFSD) \
	$(DEV_CRUN) \
	$(DEV_UROOT) \
	$(DEV_AGENT) \
	$(DEV_INITRAMFS) \
	$(DEV_BUNDLE)

# The component recipes use arrays, pipefail and EXIT traps. Restrict Bash to
# these targets rather than changing the shell used by the rest of the build.
$(DEV_COMPONENT_ARTIFACTS): SHELL := bash
