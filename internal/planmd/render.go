// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 Donald Gifford

package planmd

import (
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"slices"
	"strings"

	"github.com/donaldgifford/sluice/internal/mirror"
)

// DefaultMaxBytes keeps a rendered plan under GitHub's 65,536-character
// comment limit with room for a marker and a footer the caller adds.
const DefaultMaxBytes = 60000

// DefaultTitle heads every rendered plan.
const DefaultTitle = "sluice plan"

// noChanges matches the human plan's empty-plan line.
const noChanges = "No changes. Mirror matches the manifest."

// Options controls rendering. The zero value uses the defaults.
type Options struct {
	// Title is the heading; empty means DefaultTitle.
	Title string
	// MaxBytes caps the output size; zero means DefaultMaxBytes.
	MaxBytes int
}

// Decode reads one plan --json document strictly: unknown fields and
// trailing data are errors, and every category must be present.
func Decode(r io.Reader) (*mirror.Plan, error) {
	dec := json.NewDecoder(r)
	dec.DisallowUnknownFields()

	var raw struct {
		Add         *[]mirror.VersionChange `json:"add"`
		Remove      *[]mirror.VersionRef    `json:"remove"`
		AddPlatform *[]mirror.VersionChange `json:"add_platform"`
	}
	if err := dec.Decode(&raw); err != nil {
		return nil, fmt.Errorf("decoding plan JSON: %w", err)
	}
	if dec.More() {
		return nil, errors.New("decoding plan JSON: trailing data after the plan")
	}
	if raw.Add == nil || raw.Remove == nil || raw.AddPlatform == nil {
		return nil, errors.New("decoding plan JSON: add, remove, and add_platform are all required")
	}
	return &mirror.Plan{Add: *raw.Add, Remove: *raw.Remove, AddPlatform: *raw.AddPlatform}, nil
}

// Render returns the Markdown for p.
func Render(p *mirror.Plan, opts Options) string {
	title := opts.Title
	if title == "" {
		title = DefaultTitle
	}
	maxBytes := opts.MaxBytes
	if maxBytes <= 0 {
		maxBytes = DefaultMaxBytes
	}

	var head strings.Builder
	fmt.Fprintf(&head, "### %s\n\n", title)
	if p.Empty() {
		head.WriteString(noChanges + "\n")
		return head.String()
	}
	fmt.Fprintf(&head, "**%s**\n", p.Summary())

	sections := providerSections(p)
	out := head.String()
	for i, sec := range sections {
		// Keep a section only if, should the next one not fit, the note
		// covering everything after it still does.
		need := len(out) + len(sec.text)
		if i < len(sections)-1 {
			need += len(truncationNote(sections[i+1:]))
		}
		if need > maxBytes {
			return out + truncationNote(sections[i:])
		}
		out += sec.text
	}
	return out
}

// section is one provider's rendered table and its row count.
type section struct {
	provider string
	rows     int
	text     string
}

// providerSections groups the plan's rows by provider, providers sorted
// lexically and rows in add, remove, platform-add order, matching the
// human plan.
func providerSections(p *mirror.Plan) []section {
	rows := make(map[string][]string)
	for _, c := range p.Add {
		rows[c.Provider] = append(rows[c.Provider],
			fmt.Sprintf("| add | `%s` | %s |", c.Version, platformList(c.Platforms)))
	}
	for _, r := range p.Remove {
		rows[r.Provider] = append(rows[r.Provider],
			fmt.Sprintf("| remove (yank) | `%s` | every served platform, moved to `_quarantine/` |", r.Version))
	}
	for _, c := range p.AddPlatform {
		rows[c.Provider] = append(rows[c.Provider],
			fmt.Sprintf("| platform add | `%s` | %s |", c.Version, platformList(c.Platforms)))
	}

	providers := make([]string, 0, len(rows))
	for provider := range rows {
		providers = append(providers, provider)
	}
	slices.Sort(providers)

	sections := make([]section, 0, len(providers))
	for _, provider := range providers {
		var b strings.Builder
		fmt.Fprintf(&b, "\n#### `%s`\n\n", provider)
		b.WriteString("| Action | Version | Platforms |\n")
		b.WriteString("| --- | --- | --- |\n")
		for _, row := range rows[provider] {
			b.WriteString(row + "\n")
		}
		sections = append(sections, section{provider: provider, rows: len(rows[provider]), text: b.String()})
	}
	return sections
}

// truncationNote says what was left out when rest does not fit.
func truncationNote(rest []section) string {
	n := 0
	for _, s := range rest {
		n += s.rows
	}
	return fmt.Sprintf("\n> [!NOTE]\n> Truncated to fit a comment: %d more %s (%d %s) not shown. "+
		"The full plan is in the job's plan JSON.\n",
		len(rest), pluralize(len(rest), "provider", "providers"), n, pluralize(n, "row", "rows"))
}

func platformList(platforms []string) string {
	quoted := make([]string, len(platforms))
	for i, p := range platforms {
		quoted[i] = "`" + p + "`"
	}
	return strings.Join(quoted, ", ")
}

func pluralize(n int, one, many string) string {
	if n == 1 {
		return one
	}
	return many
}
