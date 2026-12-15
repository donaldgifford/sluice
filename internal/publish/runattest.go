// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 Donald Gifford

package publish

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"time"

	"github.com/donaldgifford/sluice/internal/mirror"
)

const (
	// runPredicateType identifies sluice's run-level apply attestation.
	runPredicateType = "https://github.com/donaldgifford/sluice/apply-run/v1"

	// runMetaPrefix holds one record and its attestation per run.
	runMetaPrefix = "_meta/runs/"
)

// RunOutcome is how an attested apply ended.
type RunOutcome string

// The outcomes an attested apply records.
const (
	OutcomeApplied   RunOutcome = "applied"
	OutcomeNoChanges RunOutcome = "no_changes"
	OutcomeConflict  RunOutcome = "conflict"
	OutcomeFailed    RunOutcome = "failed"
)

// OutcomeOf classifies an apply result: nil is applied, a conditional
// write conflict is conflict, anything else is failed.
func OutcomeOf(err error) RunOutcome {
	switch {
	case err == nil:
		return OutcomeApplied
	case errors.Is(err, ErrConflict):
		return OutcomeConflict
	default:
		return OutcomeFailed
	}
}

// RunRecord is the evidence one apply leaves under _meta/runs/: the
// change set, how it ended, and the commit and CI run that made it.
// It is both the attestation's predicate and its subject.
type RunRecord struct {
	RunID             string       `json:"run_id"`
	RunURL            string       `json:"run_url,omitempty"`
	Repository        string       `json:"repository,omitempty"`
	AuthorizingCommit string       `json:"authorizing_commit,omitempty"`
	Plan              *mirror.Plan `json:"plan"`
	Outcome           RunOutcome   `json:"outcome"`
	Error             string       `json:"error,omitempty"`
	StartedAt         time.Time    `json:"started_at"`
	FinishedAt        time.Time    `json:"finished_at"`
}

// runIDPattern keeps a run ID usable as one key segment.
var runIDPattern = regexp.MustCompile(`^[A-Za-z0-9][A-Za-z0-9._-]{0,127}$`)

// ValidateRunID reports whether id can key a run record.
func ValidateRunID(id string) error {
	if !runIDPattern.MatchString(id) {
		return fmt.Errorf("run ID %q must be 1-128 letters, digits, dots, underscores, or hyphens", id)
	}
	return nil
}

// RunRecordKey is the bucket key of a run's record.
func RunRecordKey(runID string) string {
	return runMetaPrefix + runID + ".json"
}

// RunBundleKey is the bucket key of a run's Sigstore bundle: the signed
// in-toto envelope over the record plus everything needed to verify it
// (transparency-log entry, and the certificate when signing keyless).
func RunBundleKey(runID string) string {
	return RunRecordKey(runID) + ".sigstore.json"
}

// AttestRun signs rec with cosign attest-blob and writes the record and
// its Sigstore bundle under _meta/runs/. In full mode both writes are
// create-only, so evidence for a run is never overwritten. It returns
// the keys written. Verify with
//
//	cosign verify-blob-attestation --type <runPredicateType> \
//	  --bundle <id>.json.sigstore.json --new-bundle-format <id>.json
func AttestRun(ctx context.Context, b Bucket, s *Signer, mode Mode, rec *RunRecord) (keys []string, err error) {
	if err := ValidateRunID(rec.RunID); err != nil {
		return nil, err
	}
	if s.bin == "" {
		if err := s.Preflight(ctx); err != nil {
			return nil, err
		}
	}

	body, err := json.MarshalIndent(rec, "", "  ")
	if err != nil {
		return nil, fmt.Errorf("encoding run record: %w", err)
	}
	dir, err := os.MkdirTemp("", "sluice-run-")
	if err != nil {
		return nil, fmt.Errorf("staging run record: %w", err)
	}
	defer func() {
		if rerr := os.RemoveAll(dir); rerr != nil && err == nil {
			err = fmt.Errorf("removing run staging dir: %w", rerr)
		}
	}()

	recordPath := filepath.Join(dir, "record.json")
	if err := os.WriteFile(recordPath, body, 0o600); err != nil {
		return nil, fmt.Errorf("staging run record: %w", err)
	}
	bundlePath := recordPath + ".sigstore.json"
	args := []string{
		"attest-blob", "--yes",
		"--predicate", recordPath,
		"--type", runPredicateType,
		"--bundle", bundlePath,
		"--new-bundle-format",
	}
	if s.keyRef != "" {
		args = append(args, "--key", s.keyRef)
	}
	args = append(args, recordPath)
	if _, err := s.run(ctx, s.bin, args); err != nil {
		return nil, fmt.Errorf("attesting run %s: %w", rec.RunID, err)
	}

	cond := Cond{}
	if mode == ModeFull {
		cond = Cond{IfNoneMatch: true}
	}
	bundle, err := os.ReadFile(bundlePath)
	if err != nil {
		return nil, fmt.Errorf("reading run bundle: %w", err)
	}
	// The record first: a bundle never exists without its subject.
	objects := []struct {
		key  string
		body []byte
	}{
		{key: RunRecordKey(rec.RunID), body: body},
		{key: RunBundleKey(rec.RunID), body: bundle},
	}
	written := make([]string, 0, len(objects))
	for _, o := range objects {
		if _, err := b.Put(ctx, o.key, "application/json", o.body, cond); err != nil {
			return written, fmt.Errorf("writing %s: %w", o.key, err)
		}
		written = append(written, o.key)
	}
	return written, nil
}
