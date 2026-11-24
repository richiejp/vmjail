$(DEV_AGENT): FORCE | dev-prereqs
	@echo "[dev] vmjail-agent"
	@set -euo pipefail; \
	command -v go >/dev/null || { echo "go unavailable; reload the Nix dev shell" >&2; exit 1; }; \
	temporary="$@.tmp.$$$$"; \
	trap 'rm -f "$$temporary"' EXIT; \
	CGO_ENABLED=0 go build -ldflags '-s -w $(LDFLAGS)' -o "$$temporary" ./cmd/vmjail-agent; \
	if test -f "$@" && cmp -s "$$temporary" "$@"; then \
		rm -f "$$temporary"; \
	else \
		chmod 0755 "$$temporary"; \
		mv -f "$$temporary" "$@"; \
	fi; \
	trap - EXIT

dev-agent: $(DEV_AGENT)
