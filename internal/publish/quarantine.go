// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 Donald Gifford

package publish

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"strings"
)

// quarantinePrefix holds every yanked version's document, zips, and
// signing outputs, copied at their original relative keys. Like every
// reserved prefix it starts with "_", which no registry hostname can,
// so quarantined keys never collide with served content.
const quarantinePrefix = "_quarantine/"

// legacyRetiredPrefix is where degraded-mode applies before quarantine
// copied yanked artifacts. Apply moves anything left there into
// quarantinePrefix.
const legacyRetiredPrefix = "_retired/"

// migrateLegacyRetired moves objects under the legacy _retired/
// prefix to the same relative key under _quarantine/. Each object is
// copied before its original is deleted, so an interrupted migration
// loses nothing and the next apply finishes it.
func (a *Applier) migrateLegacyRetired(ctx context.Context) error {
	keys, err := a.bucket.List(ctx, legacyRetiredPrefix)
	if err != nil {
		return fmt.Errorf("listing %s: %w", legacyRetiredPrefix, err)
	}
	for _, key := range keys {
		body, _, err := a.bucket.Get(ctx, key)
		if errors.Is(err, ErrNotFound) {
			continue
		}
		if err != nil {
			return fmt.Errorf("migrating %s: %w", key, err)
		}
		dest := quarantinePrefix + strings.TrimPrefix(key, legacyRetiredPrefix)
		if _, err := a.bucket.Put(ctx, dest, "application/octet-stream", body, Cond{}); err != nil {
			return fmt.Errorf("migrating %s: %w", key, err)
		}
		if _, err := a.bucket.Delete(ctx, key); err != nil {
			return fmt.Errorf("migrating %s: %w", key, err)
		}
		a.log.InfoContext(ctx, "migrated legacy retired object",
			slog.String("source_key", key), slog.String("dest_key", dest))
	}
	return nil
}
