// Package connproxy relays byte streams between two network connections.
package connproxy

import (
	"context"
	"io"
	"net"
	"sync"

	"github.com/richiejp/vmjail/internal/oops"
)

// Pump copies bytes in both directions until both streams finish or ctx is
// cancelled. It half-closes each destination after its source reaches EOF.
// Callers retain ownership of both connections.
func Pump(ctx context.Context, a, b net.Conn) error {
	done := make(chan struct{})
	defer close(done)

	go func() {
		select {
		case <-ctx.Done():
			oops.Skip("connproxy: context close a", a.Close(), net.ErrClosed)
			oops.Skip("connproxy: context close b", b.Close(), net.ErrClosed)
		case <-done:
		}
	}()

	var wg sync.WaitGroup
	errCh := make(chan error, 2)

	wg.Add(2)
	go copyHalfClose(&wg, errCh, b, a)
	go copyHalfClose(&wg, errCh, a, b)

	wg.Wait()
	close(errCh)

	for err := range errCh {
		if err != nil && !oops.IsExpectedPumpExit(err) {
			return err
		}
	}

	return nil
}

func copyHalfClose(wg *sync.WaitGroup, errCh chan<- error, dst, src net.Conn) {
	defer wg.Done()

	_, err := io.Copy(dst, src)
	if closeWriter, ok := dst.(interface{ CloseWrite() error }); ok {
		oops.Skip("connproxy: close write", closeWriter.CloseWrite(), net.ErrClosed)
	}

	errCh <- err
}
