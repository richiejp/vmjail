package nsjail

import (
	"fmt"
	"net"

	"github.com/richiejp/vmjail/internal/cli"
)

const defaultBindHost = "127.0.0.1"

type publishedPortSpec struct {
	hostPort      uint32
	containerPort uint32
}

func effectiveBindHost(host string) string {
	if host == "" {
		return defaultBindHost
	}

	return host
}

func validateBindHost(host string) error {
	host = effectiveBindHost(host)
	if net.ParseIP(host) == nil {
		return fmt.Errorf("invalid --bindhost IP address %q", host)
	}

	return nil
}

func parsePublishedPorts(values []string) ([]publishedPortSpec, error) {
	ports := make([]publishedPortSpec, 0, len(values))
	seen := make(map[uint32]bool, len(values))

	for _, value := range values {
		host, container, err := cli.ParsePortMappingArg(value)
		if err != nil {
			return nil, fmt.Errorf("--publish %q: %w", value, err)
		}
		if seen[host] {
			return nil, fmt.Errorf("--publish: duplicate host port %d", host)
		}

		seen[host] = true
		ports = append(ports, publishedPortSpec{
			hostPort:      host,
			containerPort: container,
		})
	}

	return ports, nil
}
