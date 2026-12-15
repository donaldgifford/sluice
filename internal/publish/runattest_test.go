// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 Donald Gifford

package publish

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"slices"
	"testing"
	"time"

	"github.com/donaldgifford/sluice/internal/mirror"
)

func testRunRecord(runID string) *RunRecord {
	return &RunRecord{
		RunID:             runID,
		RunURL:            "https://github.com/example-org/approved-providers/actions/runs/42",
		Repository:        "example-org/approved-providers",
		AuthorizingCommit: "commit-sha-123",
		Plan: &mirror.Plan{
			Add: []mirror.VersionChange{{
				Provider: "registry.terraform.io/hashicorp/null", Version: "3.2.4", Platforms: []string{"linux_amd64"},
			}},
			Remove:      []mirror.VersionRef{},
			AddPlatform: []mirror.VersionChange{},
		},
		Outcome:    OutcomeApplied,
		StartedAt:  time.Date(2026, 12, 15, 10, 0, 0, 0, time.UTC),
		FinishedAt: time.Date(2026, 12, 15, 10, 1, 0, 0, time.UTC),
	}
}

func TestAttestRunWritesRecordAndBundle(t *testing.T) {
	t.Parallel()

	for _, keyRef := range []string{"", "cosign.key"} {
		t.Run("key="+keyRef, func(t *testing.T) {
			t.Parallel()

			b := newFakeBucket()
			s, r := newTestSigner(t, keyRef, "v2.6.1")
			keys, err := AttestRun(context.Background(), b, s, ModeFull, testRunRecord("42-1"))
			if err != nil {
				t.Fatalf("AttestRun() unexpected error: %v", err)
			}
			want := []string{"_meta/runs/42-1.json", "_meta/runs/42-1.json.sigstore.json"}
			if !slices.Equal(keys, want) {
				t.Errorf("AttestRun() keys = %v, want %v", keys, want)
			}

			body, _, err := b.Get(context.Background(), RunRecordKey("42-1"))
			if err != nil {
				t.Fatalf("reading record: %v", err)
			}
			var got RunRecord
			if err := json.Unmarshal(body, &got); err != nil {
				t.Fatalf("decoding record: %v", err)
			}
			if got.Outcome != OutcomeApplied || got.RunID != "42-1" || len(got.Plan.Add) != 1 {
				t.Errorf("record = %+v", got)
			}

			attest := r.calls[len(r.calls)-1]
			for _, arg := range []string{"attest-blob", runPredicateType, "--bundle", "--new-bundle-format"} {
				if !slices.Contains(attest, arg) {
					t.Errorf("cosign call %v lacks %q", attest, arg)
				}
			}
			if hasKey := slices.Contains(attest, "--key"); hasKey != (keyRef != "") {
				t.Errorf("cosign call --key present = %v, want %v", hasKey, keyRef != "")
			}
		})
	}
}

func TestAttestRunNeverOverwritesEvidence(t *testing.T) {
	t.Parallel()

	b := newFakeBucket()
	s, _ := newTestSigner(t, "", "v2.6.1")
	ctx := context.Background()
	if _, err := AttestRun(ctx, b, s, ModeFull, testRunRecord("9")); err != nil {
		t.Fatalf("first AttestRun() unexpected error: %v", err)
	}
	_, err := AttestRun(ctx, b, s, ModeFull, testRunRecord("9"))
	if !errors.Is(err, ErrConflict) {
		t.Errorf("second AttestRun() error = %v, want ErrConflict", err)
	}
}

func TestAttestRunDegradedWritesUnconditionally(t *testing.T) {
	t.Parallel()

	b := newFakeBucket()
	s, _ := newTestSigner(t, "", "v2.6.1")
	ctx := context.Background()
	for range 2 {
		if _, err := AttestRun(ctx, b, s, ModeDegraded, testRunRecord("9")); err != nil {
			t.Fatalf("AttestRun() unexpected error: %v", err)
		}
	}
}

func TestAttestRunErrors(t *testing.T) {
	t.Parallel()

	tests := []struct {
		name    string
		runID   string
		version string
		failOn  string
	}{
		{name: "empty run ID", runID: "", version: "v2.6.1"},
		{name: "run ID with a slash", runID: "42/1", version: "v2.6.1"},
		{name: "cosign too old", runID: "42", version: "v2.2.0"},
		{name: "attest-blob fails", runID: "42", version: "v2.6.1", failOn: "attest-blob"},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			t.Parallel()

			b := newFakeBucket()
			s, r := newTestSigner(t, "", tt.version)
			r.failOn = tt.failOn
			if _, err := AttestRun(context.Background(), b, s, ModeFull, testRunRecord(tt.runID)); err == nil {
				t.Fatal("AttestRun() = nil error, want an error")
			}
			if keys, _ := b.List(context.Background(), runMetaPrefix); len(keys) != 0 {
				t.Errorf("a failed attestation wrote %v", keys)
			}
		})
	}
}

func TestOutcomeOf(t *testing.T) {
	t.Parallel()

	tests := []struct {
		err  error
		want RunOutcome
	}{
		{err: nil, want: OutcomeApplied},
		{err: fmt.Errorf("index changed: %w", ErrConflict), want: OutcomeConflict},
		{err: errors.New("registry unreachable"), want: OutcomeFailed},
	}
	for _, tt := range tests {
		if got := OutcomeOf(tt.err); got != tt.want {
			t.Errorf("OutcomeOf(%v) = %q, want %q", tt.err, got, tt.want)
		}
	}
}
