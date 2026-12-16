// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 Donald Gifford

package main

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"strings"
	"testing"
	"time"

	"github.com/donaldgifford/sluice/internal/publish"
)

func attestOpts(runID string) *applyOpts {
	return &applyOpts{
		autoApprove: true,
		attest: runAttestOpts{
			enabled:    true,
			runID:      runID,
			runURL:     "https://github.com/example-org/approved-providers/actions/runs/42",
			repository: "example-org/approved-providers",
			commit:     "test-commit",
		},
	}
}

func readRunRecord(t *testing.T, b *fakeBucket, runID string) publish.RunRecord {
	t.Helper()

	body, ok := b.objects[publish.RunRecordKey(runID)]
	if !ok {
		t.Fatalf("no run record at %s; keys: %v", publish.RunRecordKey(runID), b.ops)
	}
	var rec publish.RunRecord
	if err := json.Unmarshal(body, &rec); err != nil {
		t.Fatalf("decoding run record: %v", err)
	}
	if _, ok := b.objects[publish.RunBundleKey(runID)]; !ok {
		t.Errorf("run record %s has no Sigstore bundle", runID)
	}
	return rec
}

func TestRunApplyAttestsAppliedRun(t *testing.T) {
	installFakeCosign(t) // t.Setenv: no t.Parallel

	b := driftedBucket()
	b.writable = true
	deps, _ := testApplyDeps(b)
	start := time.Date(2026, 12, 15, 10, 0, 0, 0, time.UTC)
	deps.now = func() time.Time { return start }

	if err := runApply(context.Background(), loadPlanManifest(t), deps, attestOpts("42-1"),
		strings.NewReader(""), &bytes.Buffer{}); err != nil {
		t.Fatalf("runApply() unexpected error: %v", err)
	}

	rec := readRunRecord(t, b, "42-1")
	if rec.Outcome != publish.OutcomeApplied {
		t.Errorf("outcome = %q, want applied", rec.Outcome)
	}
	if len(rec.Plan.Add) != 1 || len(rec.Plan.Remove) != 1 || len(rec.Plan.AddPlatform) != 1 {
		t.Errorf("record plan = %+v, want the applied change set", rec.Plan)
	}
	if rec.AuthorizingCommit != "test-commit" || rec.Repository != "example-org/approved-providers" ||
		!rec.StartedAt.Equal(start) {
		t.Errorf("record provenance = %+v", rec)
	}
	// The evidence lands after every mirror write.
	if last := b.ops[len(b.ops)-1]; last != "put "+publish.RunBundleKey("42-1") {
		t.Errorf("last write = %s, want the run bundle", last)
	}
}

func TestRunApplyAttestsNoChanges(t *testing.T) {
	installFakeCosign(t) // t.Setenv: no t.Parallel

	b := syncedBucket()
	b.writable = true
	deps, _ := testApplyDeps(b)

	if err := runApply(context.Background(), loadPlanManifest(t), deps, attestOpts("43"),
		strings.NewReader(""), &bytes.Buffer{}); err != nil {
		t.Fatalf("runApply() unexpected error: %v", err)
	}
	if rec := readRunRecord(t, b, "43"); rec.Outcome != publish.OutcomeNoChanges {
		t.Errorf("outcome = %q, want no_changes", rec.Outcome)
	}
}

func TestRunApplyAttestsFailedRun(t *testing.T) {
	installFakeCosign(t) // t.Setenv: no t.Parallel

	b := driftedBucket()
	b.writable = true
	deps, ff := testApplyDeps(b)
	fetchErr := errors.New("registry unreachable")
	ff.err = fetchErr

	err := runApply(context.Background(), loadPlanManifest(t), deps, attestOpts("44"),
		strings.NewReader(""), &bytes.Buffer{})
	if !errors.Is(err, fetchErr) {
		t.Fatalf("runApply() error = %v, want the fetch failure", err)
	}
	rec := readRunRecord(t, b, "44")
	if rec.Outcome != publish.OutcomeFailed || !strings.Contains(rec.Error, "registry unreachable") {
		t.Errorf("record = %+v, want failed with the error", rec)
	}
	// A failed apply leaves the index untouched.
	if string(b.objects[awsSrc+"/index.json"]) != `{"versions":{"6.1.0":{},"6.2.0":{}}}` {
		t.Errorf("index changed by a failed apply: %s", b.objects[awsSrc+"/index.json"])
	}
}

func TestRunApplyAttestRequiresAutoApproveAndRunID(t *testing.T) {
	t.Parallel()

	tests := []struct {
		name string
		opts *applyOpts
		want string
	}{
		{
			name: "no auto-approve",
			opts: &applyOpts{attest: runAttestOpts{enabled: true, runID: "1"}},
			want: "requires --auto-approve",
		},
		{
			name: "no run ID",
			opts: &applyOpts{autoApprove: true, attest: runAttestOpts{enabled: true}},
			want: "--run-id",
		},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			t.Parallel()

			b := driftedBucket()
			deps, _ := testApplyDeps(b)
			err := runApply(context.Background(), loadPlanManifest(t), deps, tt.opts,
				strings.NewReader(""), &bytes.Buffer{})
			if err == nil || !strings.Contains(err.Error(), tt.want) {
				t.Errorf("runApply() error = %v, want it to mention %q", err, tt.want)
			}
			if len(b.ops) != 0 {
				t.Errorf("a refused attested apply wrote %v", b.ops)
			}
		})
	}
}

func TestDefaultRunIDAndURL(t *testing.T) {
	t.Setenv("GITHUB_RUN_ID", "123")
	t.Setenv("GITHUB_RUN_ATTEMPT", "2")
	t.Setenv("GITHUB_SERVER_URL", "https://github.com")
	t.Setenv("GITHUB_REPOSITORY", "example-org/approved-providers")

	if got := defaultRunID(); got != "123-2" {
		t.Errorf("defaultRunID() = %q, want 123-2", got)
	}
	if got, want := defaultRunURL(), "https://github.com/example-org/approved-providers/actions/runs/123"; got != want {
		t.Errorf("defaultRunURL() = %q, want %q", got, want)
	}

	t.Setenv("GITHUB_RUN_ID", "")
	if got := defaultRunID(); got != "" {
		t.Errorf("defaultRunID() outside Actions = %q, want empty", got)
	}
	if got := defaultRunURL(); got != "" {
		t.Errorf("defaultRunURL() outside Actions = %q, want empty", got)
	}
}
