// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 Donald Gifford

package main

import (
	"bufio"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"strings"
	"time"

	"github.com/donaldgifford/sluice/internal/config"
	"github.com/donaldgifford/sluice/internal/mirror"
	"github.com/donaldgifford/sluice/internal/publish"
)

type applyOpts struct {
	autoApprove      bool
	jsonOut          bool
	allowUnversioned bool
	attest           runAttestOpts
}

// runAttestOpts drives --attest-run: one signed record per run under
// _meta/runs/, written whatever the outcome.
type runAttestOpts struct {
	enabled    bool
	runID      string
	runURL     string
	repository string
	commit     string
}

// applyDeps are apply's injected collaborators; production wiring
// lives in newApplyCmd, tests substitute fakes.
type applyDeps struct {
	bucket publish.Bucket
	fetch  publish.Fetcher
	signer *publish.Signer
	log    *slog.Logger
	now    func() time.Time // nil means time.Now
}

func (d applyDeps) clock() time.Time {
	if d.now != nil {
		return d.now()
	}
	return time.Now()
}

// runApply is the apply sequence: read → diff → render → confirm →
// execute. The read happens inside this process so the conditional
// index write guards the entire window, including the confirmation
// pause — there is no plan file to go stale.
func runApply(ctx context.Context, m *config.Manifest, deps applyDeps, opts *applyOpts, in io.Reader, out io.Writer) error {
	if err := opts.validate(); err != nil {
		return err
	}
	started := deps.clock()

	plan, actual, err := computePlan(ctx, m, deps.bucket)
	if err != nil {
		return err
	}
	if plan.Empty() {
		if _, err := io.WriteString(out, "No changes. Mirror matches the manifest.\n"); err != nil {
			return err
		}
		if !opts.attest.enabled {
			return nil
		}
		mode, err := writableMode(ctx, deps.bucket, opts.allowUnversioned)
		if err != nil {
			return err
		}
		return attestRun(ctx, deps, mode, &opts.attest, plan, started, nil)
	}

	rendered := renderPlan(plan, actual.Observed())
	if opts.jsonOut {
		data, err := json.MarshalIndent(plan, "", "  ")
		if err != nil {
			return fmt.Errorf("encoding plan: %w", err)
		}
		rendered = string(data) + "\n"
	}
	if _, err := io.WriteString(out, rendered); err != nil {
		return err
	}

	if !opts.autoApprove {
		ok, err := confirm(in, out)
		if err != nil {
			return err
		}
		if !ok {
			return errors.New("apply cancelled — no changes were made")
		}
	}

	// Probe after confirmation so declined and empty runs stay
	// write-free; refusal still precedes fetch, sign, and every
	// mutation.
	mode, err := writableMode(ctx, deps.bucket, opts.allowUnversioned)
	if err != nil {
		return err
	}

	applyErr := publish.NewApplier(deps.bucket, deps.fetch, deps.signer, deps.log, mode).Apply(ctx, plan, actual)
	if !opts.attest.enabled {
		return applyErr
	}
	// The record carries the failure; the exit code still reflects it.
	return errors.Join(applyErr, attestRun(ctx, deps, mode, &opts.attest, plan, started, applyErr))
}

// validate rejects flag combinations before anything is read.
func (o *applyOpts) validate() error {
	if o.jsonOut && !o.autoApprove {
		return errors.New("--json is non-interactive and requires --auto-approve")
	}
	if !o.attest.enabled {
		return nil
	}
	if !o.autoApprove {
		return errors.New("--attest-run records a CI run and requires --auto-approve")
	}
	if err := publish.ValidateRunID(o.attest.runID); err != nil {
		return fmt.Errorf("--attest-run needs --run-id (default $GITHUB_RUN_ID-$GITHUB_RUN_ATTEMPT): %w", err)
	}
	return nil
}

// writableMode probes the backend and refuses a degraded one unless
// the operator opted in.
func writableMode(ctx context.Context, b publish.Bucket, allowUnversioned bool) (publish.Mode, error) {
	caps, err := publish.Probe(ctx, b)
	if err != nil {
		return "", err
	}
	if caps.Mode == publish.ModeDegraded && !allowUnversioned {
		return "", fmt.Errorf("backend is %s: conditional writes or versioning unsupported — "+
			"re-run with --allow-unversioned-backend to proceed without the single-writer guarantee",
			caps.Summary())
	}
	return caps.Mode, nil
}

// attestRun writes the run's signed record. applyErr is the apply's
// result; nil with an empty plan records no_changes.
func attestRun(ctx context.Context, deps applyDeps, mode publish.Mode, o *runAttestOpts,
	plan *mirror.Plan, started time.Time, applyErr error,
) error {
	rec := publish.RunRecord{
		RunID:             o.runID,
		RunURL:            o.runURL,
		Repository:        o.repository,
		AuthorizingCommit: o.commit,
		Plan:              plan,
		Outcome:           publish.OutcomeOf(applyErr),
		StartedAt:         started.UTC(),
		FinishedAt:        deps.clock().UTC(),
	}
	if applyErr == nil && plan.Empty() {
		rec.Outcome = publish.OutcomeNoChanges
	}
	if applyErr != nil {
		rec.Error = applyErr.Error()
	}
	keys, err := publish.AttestRun(ctx, deps.bucket, deps.signer, mode, &rec)
	if err != nil {
		return fmt.Errorf("attesting run %s: %w", o.runID, err)
	}
	deps.log.Info("run attested",
		slog.String("run_id", o.runID),
		slog.String("outcome", string(rec.Outcome)),
		slog.Any("keys", keys))
	return nil
}

// confirm requires the literal "yes"; anything else — including EOF —
// declines.
func confirm(in io.Reader, out io.Writer) (bool, error) {
	if _, err := io.WriteString(out, "\nDo you want to apply these changes? Only 'yes' is accepted: "); err != nil {
		return false, err
	}
	scanner := bufio.NewScanner(in)
	if !scanner.Scan() {
		if err := scanner.Err(); err != nil {
			return false, fmt.Errorf("reading confirmation: %w", err)
		}
		return false, nil // EOF: decline
	}
	return strings.TrimSpace(scanner.Text()) == "yes", nil
}
