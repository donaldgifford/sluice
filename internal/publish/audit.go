// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 Donald Gifford

package publish

import (
	"context"
	"log/slog"
)

// auditEntry is one publish/retract event. Every field is always
// emitted; empty strings mark the unknowable (sha256 and signing key
// on retract — the mirror protocol stores neither; s3_version_id on
// unversioned buckets, where its emptiness is itself a signal). Yank
// is permanent on degraded backends — nothing versions the deleted
// objects — so retracts there are covered by _retired/ copies (see
// Applier) rather than prior versions.
type auditEntry struct {
	action       string // "publish" or "retract"
	provider     string
	version      string
	platform     string
	h1           string
	sha256       string
	signingKeyID string
	s3VersionID  string
}

// audit emits the structured audit line. The schema is a contract —
// asserted key-for-key in tests; changing it breaks downstream log
// pipelines.
func (a *Applier) audit(ctx context.Context, e *auditEntry) {
	a.log.LogAttrs(ctx, slog.LevelInfo, "audit",
		slog.String("action", e.action),
		slog.String("provider", e.provider),
		slog.String("version", e.version),
		slog.String("platform", e.platform),
		slog.String("h1", e.h1),
		slog.String("sha256", e.sha256),
		slog.String("signing_key_id", e.signingKeyID),
		slog.String("s3_version_id", e.s3VersionID),
	)
}

// quarantineEntry is one object's move into quarantine: where it was
// served, where its copy lives, and the version IDs of the copy and
// of the delete marker that removed the original (empty on
// unversioned backends).
type quarantineEntry struct {
	provider        string
	version         string
	sourceKey       string
	destKey         string
	destVersionID   string
	sourceVersionID string
}

// auditQuarantine emits the per-object quarantine audit line, alongside
// the per-platform retract lines.
func (a *Applier) auditQuarantine(ctx context.Context, e *quarantineEntry) {
	a.log.LogAttrs(ctx, slog.LevelInfo, "audit",
		slog.String("action", "quarantine"),
		slog.String("provider", e.provider),
		slog.String("version", e.version),
		slog.String("source_key", e.sourceKey),
		slog.String("dest_key", e.destKey),
		slog.String("dest_version_id", e.destVersionID),
		slog.String("source_version_id", e.sourceVersionID),
	)
}
