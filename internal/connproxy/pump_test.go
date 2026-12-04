package connproxy

import (
	"context"
	"io"
	"net"
	"testing"
	"time"
)

func TestPumpBidirectional(t *testing.T) {
	a, proxyA := net.Pipe()
	proxyB, b := net.Pipe()
	t.Cleanup(func() {
		_ = a.Close()
		_ = b.Close()
	})

	done := make(chan error, 1)
	go func() { done <- Pump(t.Context(), proxyA, proxyB) }()

	assertRelayed(t, a, b, "a to b")
	assertRelayed(t, b, a, "b to a")

	_ = a.Close()
	_ = b.Close()
	select {
	case err := <-done:
		if err != nil {
			t.Fatal(err)
		}
	case <-time.After(time.Second):
		t.Fatal("Pump did not finish after both peers closed")
	}
}

func TestPumpCancellation(t *testing.T) {
	a, proxyA := net.Pipe()
	proxyB, b := net.Pipe()
	t.Cleanup(func() {
		_ = a.Close()
		_ = b.Close()
	})

	ctx, cancel := context.WithCancel(context.Background())
	done := make(chan error, 1)
	go func() { done <- Pump(ctx, proxyA, proxyB) }()
	cancel()

	select {
	case err := <-done:
		if err != nil {
			t.Fatal(err)
		}
	case <-time.After(time.Second):
		t.Fatal("Pump did not finish after cancellation")
	}
}

func assertRelayed(t *testing.T, src, dst net.Conn, message string) {
	t.Helper()

	go func() { _, _ = io.WriteString(src, message) }()
	got := make([]byte, len(message))
	if _, err := io.ReadFull(dst, got); err != nil {
		t.Fatal(err)
	}
	if string(got) != message {
		t.Fatalf("relayed %q, want %q", got, message)
	}
}
