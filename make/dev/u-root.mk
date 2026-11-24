$(DEV_UROOT): FORCE | dev-prereqs
	@echo "[dev] u-root"
	@set -euo pipefail; \
	command -v go >/dev/null || { echo "go unavailable; reload the Nix dev shell" >&2; exit 1; }; \
	temporary="$@.tmp.$$$$"; \
	trap 'rm -f "$$temporary"' EXIT; \
	( cd third_party/u-root; CGO_ENABLED=0 go build -o "$(CURDIR)/$$temporary" . ); \
	if test -f "$@" && cmp -s "$$temporary" "$@"; then \
		rm -f "$$temporary"; \
	else \
		chmod 0755 "$$temporary"; \
		mv -f "$$temporary" "$@"; \
	fi; \
	trap - EXIT

dev-u-root: $(DEV_UROOT)
