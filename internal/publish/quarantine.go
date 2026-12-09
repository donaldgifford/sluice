// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 Donald Gifford

package publish

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"slices"
	"strings"
	"time"

	"github.com/donaldgifford/sluice/internal/mirror"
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

// quarantineRecordSuffix names a version's quarantine record, written
// beside its quarantined version document.
const quarantineRecordSuffix = ".quarantine.json"

// QuarantineRecord is how sluice tracks a quarantined version: what
// was yanked, the hashes of what was moved, and who authorized it. It
// is stored at _quarantine/<source>/<version>.quarantine.json.
type QuarantineRecord struct {
	Provider          string                        `json:"provider"`
	Version           string                        `json:"version"`
	Platforms         map[string]QuarantinedArchive `json:"platforms"`
	AuthorizingCommit string                        `json:"authorizing_commit"`
	QuarantinedAt     time.Time                     `json:"quarantined_at"`
}

// QuarantinedArchive is one platform's archive in a [QuarantineRecord].
// SHA256 is empty when the zip was already missing at yank time.
type QuarantinedArchive struct {
	Archive string `json:"archive"`
	H1      string `json:"h1"`
	SHA256  string `json:"sha256"`
}

func quarantineRecordKey(source, version string) string {
	return quarantinePrefix + source + "/" + version + quarantineRecordSuffix
}

// quarantinedVersions parses quarantine record keys out of a full
// bucket listing, sorted by provider then version key.
func quarantinedVersions(keys []string) []mirror.VersionRef {
	var refs []mirror.VersionRef
	for _, k := range keys {
		rest, ok := strings.CutPrefix(k, quarantinePrefix)
		if !ok {
			continue
		}
		rest, ok = strings.CutSuffix(rest, quarantineRecordSuffix)
		if !ok {
			continue
		}
		i := strings.LastIndex(rest, "/")
		if i <= 0 {
			continue
		}
		refs = append(refs, mirror.VersionRef{Provider: rest[:i], Version: rest[i+1:]})
	}
	slices.SortFunc(refs, func(a, b mirror.VersionRef) int {
		if c := strings.Compare(a.Provider, b.Provider); c != 0 {
			return c
		}
		return strings.Compare(a.Version, b.Version)
	})
	return refs
}

// yankedObject is one serving object of a yanked version. platform is
// set on zips only, so their bytes feed the record's SHA-256.
type yankedObject struct {
	key           string
	contentType   string
	platform      string
	destVersionID string // set once copied
}

// yankedObjects lists a version's serving objects: the version
// document, then each platform's zip and its possible signing outputs.
func yankedObjects(source, version string, doc mirror.VersionDoc) []yankedObject {
	objs := make([]yankedObject, 0, 1+(1+len(uploadSuffixes))*len(doc.Archives))
	objs = append(objs, yankedObject{key: versionKey(source, version), contentType: "application/json"})
	for plat, arc := range doc.Archives {
		zip := zipKey(source, arc.URL)
		objs = append(objs, yankedObject{key: zip, contentType: "application/zip", platform: plat})
		for _, suffix := range uploadSuffixes {
			objs = append(objs, yankedObject{key: zip + suffix, contentType: "application/octet-stream"})
		}
	}
	return objs
}

// quarantine copies a yanked version's document, zips, and any
// present signing outputs under _quarantine/ at the same relative key,
// then writes its [QuarantineRecord]. It returns the objects it found
// at serving keys, which the caller removes. A copy failure aborts
// before any delete, so a failed quarantine never loses bytes.
func (a *Applier) quarantine(ctx context.Context, source, version string, actual *Actual) ([]yankedObject, error) {
	doc := actual.Docs[source][version]
	rec := QuarantineRecord{
		Provider:          source,
		Version:           version,
		Platforms:         make(map[string]QuarantinedArchive, len(doc.Archives)),
		AuthorizingCommit: a.signer.commit,
		QuarantinedAt:     a.now().UTC(),
	}
	var served []yankedObject
	for _, o := range yankedObjects(source, version, doc) {
		body, destVID, copied, err := a.copyToQuarantine(ctx, o)
		if err != nil {
			return nil, err
		}
		if copied {
			o.destVersionID = destVID
			served = append(served, o)
		}
		if o.platform == "" {
			continue
		}
		arc := QuarantinedArchive{Archive: doc.Archives[o.platform].URL}
		if hashes := doc.Archives[o.platform].Hashes; len(hashes) > 0 {
			arc.H1 = hashes[0]
		}
		if body != nil {
			sum := sha256.Sum256(body)
			arc.SHA256 = hex.EncodeToString(sum[:])
		}
		rec.Platforms[o.platform] = arc
	}

	body, err := json.Marshal(rec)
	if err != nil {
		return nil, fmt.Errorf("encoding quarantine record for %s %s: %w", source, version, err)
	}
	if _, err := a.bucket.Put(ctx, quarantineRecordKey(source, version), "application/json", body, Cond{}); err != nil {
		return nil, fmt.Errorf("writing quarantine record for %s %s: %w", source, version, err)
	}
	return served, nil
}

// copyToQuarantine copies o to its quarantine key and returns its
// bytes and the copy's version ID, reporting whether o was present at
// its serving key. An original already gone (a rerun after an
// interrupted yank) falls back to the existing copy; nil bytes mean
// neither exists, which is normal for signing outputs a signing mode
// does not produce.
func (a *Applier) copyToQuarantine(ctx context.Context, o yankedObject) (body []byte, destVID string, copied bool, err error) {
	dest := quarantinePrefix + o.key
	body, _, err = a.bucket.Get(ctx, o.key)
	switch {
	case errors.Is(err, ErrNotFound):
		body, _, err = a.bucket.Get(ctx, dest)
		if errors.Is(err, ErrNotFound) {
			return nil, "", false, nil
		}
		if err != nil {
			return nil, "", false, fmt.Errorf("quarantining %s: %w", o.key, err)
		}
		return body, "", false, nil
	case err != nil:
		return nil, "", false, fmt.Errorf("quarantining %s: %w", o.key, err)
	}
	destVID, err = a.bucket.Put(ctx, dest, o.contentType, body, Cond{})
	if err != nil {
		return nil, "", false, fmt.Errorf("quarantining %s: %w", o.key, err)
	}
	return body, destVID, true, nil
}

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
