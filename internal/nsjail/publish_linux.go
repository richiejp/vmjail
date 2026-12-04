//go:build linux

package nsjail

import (
	"context"
	"errors"
	"fmt"
	"io"
	"net"
	"strconv"
	"sync"

	"github.com/richiejp/vmjail/internal/connproxy"
	"github.com/richiejp/vmjail/internal/oops"
	"github.com/richiejp/vmjail/internal/sandbox"
)

const publishedVsockBase uint32 = 10000

type publishedPort struct {
	listener      net.Listener
	hostPort      uint32
	containerPort uint32
	vsockPort     uint32
}

func openPublishedPorts(o Options, cfg *sandbox.Config) ([]publishedPort, error) {
	specs, err := parsePublishedPorts(o.Publish)
	if err != nil {
		return nil, err
	}

	ports := make([]publishedPort, 0, len(specs))
	vsockPort := publishedVsockBase
	for _, spec := range specs {
		address := net.JoinHostPort(
			effectiveBindHost(o.BindHost),
			strconv.FormatUint(uint64(spec.hostPort), 10),
		)
		listener, err := listenTCP("tcp", address)
		if err != nil {
			closePublishedPorts(ports)
			return nil, fmt.Errorf("publish %s: %w", address, err)
		}

		ports = append(ports, publishedPort{
			listener:      listener,
			hostPort:      spec.hostPort,
			containerPort: spec.containerPort,
			vsockPort:     vsockPort,
		})
		cfg.PortForwards = append(cfg.PortForwards, sandbox.PortForward{
			VsockPort:     vsockPort,
			ContainerPort: spec.containerPort,
		})
		vsockPort++
	}

	return ports, nil
}

func closePublishedPorts(ports []publishedPort) {
	for _, port := range ports {
		oops.Skip("nsjail: close published port", port.listener.Close(), net.ErrClosed)
	}
}

func servePublishedPorts(
	ctx context.Context,
	hostSocket string,
	ports []publishedPort,
	errout io.Writer,
) func() {
	ctx, cancel := context.WithCancel(ctx)
	var accepts, connections sync.WaitGroup

	for _, port := range ports {
		accepts.Add(1)
		go func(port publishedPort) {
			defer accepts.Done()
			acceptPublishedPort(ctx, hostSocket, port, errout, &connections)
		}(port)
	}

	return func() {
		cancel()
		closePublishedPorts(ports)
		accepts.Wait()
		connections.Wait()
	}
}

func acceptPublishedPort(
	ctx context.Context,
	hostSocket string,
	port publishedPort,
	errout io.Writer,
	connections *sync.WaitGroup,
) {
	//vmjail:lint:disable=forloopbound reason="listener closure on cancellation terminates Accept"
	for {
		upstream, err := port.listener.Accept()
		if err != nil {
			if ctx.Err() == nil && !errors.Is(err, net.ErrClosed) {
				_, _ = fmt.Fprintf(errout, "publish %d:%d: accept: %v\n",
					port.hostPort, port.containerPort, err)
			}

			return
		}

		connections.Add(1)
		go func() {
			defer connections.Done()
			proxyPublishedConnection(ctx, hostSocket, port, upstream, errout)
		}()
	}
}

func proxyPublishedConnection(
	ctx context.Context,
	hostSocket string,
	port publishedPort,
	upstream net.Conn,
	errout io.Writer,
) {
	defer func() { oops.Skip("nsjail: close published client", upstream.Close(), net.ErrClosed) }()

	downstream, err := dialGuestVsock(ctx, hostSocket, port.vsockPort)
	if err != nil {
		_, _ = fmt.Fprintf(errout, "publish %d:%d: guest dial: %v\n",
			port.hostPort, port.containerPort, err)
		return
	}
	defer func() { oops.Skip("nsjail: close published guest", downstream.Close(), net.ErrClosed) }()

	if err := connproxy.Pump(ctx, upstream, downstream); err != nil {
		_, _ = fmt.Fprintf(errout, "publish %d:%d: relay: %v\n",
			port.hostPort, port.containerPort, err)
	}
}
