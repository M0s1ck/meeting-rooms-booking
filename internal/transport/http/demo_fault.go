package http

import (
	"context"
	"errors"
	"os"
	"strings"
	"time"
)

// Opt-in teaching fault, only for the authenticated rooms-list handler.
// ConfigMap volume updates are read on each request; no rollout is needed.
func demoRoomsFault(ctx context.Context) error {
	path := os.Getenv("SLO_DEMO_FILE")
	if path == "" {
		return nil
	}
	data, err := os.ReadFile(path)
	if err != nil {
		return nil
	}
	switch strings.TrimSpace(string(data)) {
	case "slow":
		timer := time.NewTimer(800 * time.Millisecond)
		defer timer.Stop()
		select {
		case <-timer.C:
			return nil
		case <-ctx.Done():
			return ctx.Err()
		}
	case "error":
		return errors.New("SLO demo: injected rooms failure")
	}
	return nil
}
