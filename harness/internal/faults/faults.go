package faults

import (
	"context"
	"fmt"
	"os/exec"
	"strings"
	"time"
)

type Injector interface {
	Inject(context.Context) error
	Recover(context.Context) error
}
type Command struct {
	Kill, RecoverCmd string
	Wait             time.Duration
}

func (c Command) Inject(ctx context.Context) error {
	if c.Kill == "" {
		return fmt.Errorf("fault command is empty")
	}
	return run(ctx, c.Kill)
}
func (c Command) Recover(ctx context.Context) error {
	if c.Wait > 0 {
		select {
		case <-ctx.Done():
			return ctx.Err()
		case <-time.After(c.Wait):
		}
	}
	if c.RecoverCmd == "" {
		return nil
	}
	return run(ctx, c.RecoverCmd)
}
func run(ctx context.Context, line string) error {
	parts := strings.Fields(line)
	if len(parts) == 0 {
		return nil
	}
	return exec.CommandContext(ctx, parts[0], parts[1:]...).Run()
}

type Noop struct{}

func (Noop) Inject(context.Context) error  { return nil }
func (Noop) Recover(context.Context) error { return nil }
