// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 Donald Gifford

package planmd

import (
	"flag"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/donaldgifford/sluice/internal/mirror"
)

var update = flag.Bool("update", false, "rewrite the golden files")

// githubCommentLimit is the most characters GitHub accepts in one
// issue or pull request comment.
const githubCommentLimit = 65536

func TestRenderGolden(t *testing.T) {
	t.Parallel()

	tests := []struct {
		name     string
		plan     string
		maxBytes int
	}{
		{
			name: "empty",
			plan: `{"add":[],"remove":[],"add_platform":[]}`,
		},
		{
			name: "adds_only",
			plan: `{"add":[
				{"provider":"registry.terraform.io/hashicorp/aws","version":"6.2.0","platforms":["darwin_arm64","linux_amd64"]},
				{"provider":"registry.terraform.io/hashicorp/aws","version":"6.3.0","platforms":["darwin_arm64","linux_amd64"]}
			],"remove":[],"add_platform":[]}`,
		},
		{
			name: "yank_only",
			plan: `{"add":[],"remove":[
				{"provider":"registry.terraform.io/hashicorp/aws","version":"6.1.0"}
			],"add_platform":[]}`,
		},
		{
			name: "platform_add",
			plan: `{"add":[],"remove":[],"add_platform":[
				{"provider":"registry.terraform.io/cloudflare/cloudflare","version":"5.4.0","platforms":["darwin_arm64","linux_arm64"]}
			]}`,
		},
		{
			name: "multiple_registries",
			plan: `{"add":[
				{"provider":"registry.opentofu.org/hashicorp/null","version":"3.2.4","platforms":["linux_amd64"]},
				{"provider":"registry.terraform.io/hashicorp/aws","version":"6.3.0","platforms":["darwin_arm64","linux_amd64"]}
			],"remove":[
				{"provider":"registry.terraform.io/hashicorp/aws","version":"6.1.0"}
			],"add_platform":[
				{"provider":"registry.terraform.io/cloudflare/cloudflare","version":"5.4.0","platforms":["darwin_arm64"]}
			]}`,
		},
		{
			// The same plan with room for only the first provider.
			name: "truncated",
			plan: `{"add":[
				{"provider":"registry.opentofu.org/hashicorp/null","version":"3.2.4","platforms":["linux_amd64"]},
				{"provider":"registry.terraform.io/hashicorp/aws","version":"6.3.0","platforms":["darwin_arm64","linux_amd64"]}
			],"remove":[
				{"provider":"registry.terraform.io/hashicorp/aws","version":"6.1.0"}
			],"add_platform":[
				{"provider":"registry.terraform.io/cloudflare/cloudflare","version":"5.4.0","platforms":["darwin_arm64"]}
			]}`,
			maxBytes: 500,
		},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			t.Parallel()

			p, err := Decode(strings.NewReader(tt.plan))
			if err != nil {
				t.Fatalf("Decode() unexpected error: %v", err)
			}
			got := Render(p, Options{MaxBytes: tt.maxBytes})
			if tt.maxBytes > 0 && len(got) > tt.maxBytes {
				t.Errorf("Render() = %d bytes, want at most %d", len(got), tt.maxBytes)
			}

			golden := filepath.Join("testdata", tt.name+".golden.md")
			if *update {
				if err := os.WriteFile(golden, []byte(got), 0o600); err != nil {
					t.Fatalf("writing golden: %v", err)
				}
			}
			want, err := os.ReadFile(golden)
			if err != nil {
				t.Fatalf("reading golden (run with -update to create it): %v", err)
			}
			if got != string(want) {
				t.Errorf("Render() drifted from %s:\ngot:\n%s\nwant:\n%s", golden, got, want)
			}
		})
	}
}

// TestRenderLargePlanFitsAComment builds a plan far over GitHub's
// comment limit and checks the default rendering fits, says what it
// dropped, and still counts the whole plan.
func TestRenderLargePlanFitsAComment(t *testing.T) {
	t.Parallel()

	p := &mirror.Plan{Remove: []mirror.VersionRef{}, AddPlatform: []mirror.VersionChange{}}
	for i := range 2000 {
		p.Add = append(p.Add, mirror.VersionChange{
			Provider:  fmt.Sprintf("registry.terraform.io/example/provider%04d", i),
			Version:   "1.0.0",
			Platforms: []string{"darwin_amd64", "darwin_arm64", "linux_amd64", "linux_arm64"},
		})
	}

	got := Render(p, Options{})
	if len(got) > DefaultMaxBytes || len(got) >= githubCommentLimit {
		t.Fatalf("Render() = %d bytes, want at most %d (GitHub limit %d)", len(got), DefaultMaxBytes, githubCommentLimit)
	}
	if !strings.Contains(got, "**Plan: 2000 to add, 0 to remove, 0 platform changes.**") {
		t.Errorf("Render() summary does not count the full plan:\n%s", got[:200])
	}
	if !strings.Contains(got, "> Truncated to fit a comment:") {
		t.Errorf("Render() dropped providers without a truncation note")
	}
	if !strings.Contains(got, "provider0000") || strings.Contains(got, "provider1999") {
		t.Errorf("Render() should keep the first providers and drop the last")
	}
}

func TestDecodeRejectsContractViolations(t *testing.T) {
	t.Parallel()

	tests := []struct {
		name string
		in   string
	}{
		{name: "not JSON", in: `plan:`},
		{name: "missing category", in: `{"add":[],"remove":[]}`},
		{name: "null category", in: `{"add":null,"remove":[],"add_platform":[]}`},
		{name: "unknown field", in: `{"add":[],"remove":[],"add_platform":[],"replace":[]}`},
		{
			name: "unknown nested field",
			in:   `{"add":[{"provider":"a/b/c","version":"1.0.0","platforms":["linux_amd64"],"sha":"x"}],"remove":[],"add_platform":[]}`,
		},
		{name: "trailing document", in: `{"add":[],"remove":[],"add_platform":[]}{}`},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			t.Parallel()

			if _, err := Decode(strings.NewReader(tt.in)); err == nil {
				t.Errorf("Decode(%s) = nil error, want an error", tt.in)
			}
		})
	}
}

func TestRenderTitle(t *testing.T) {
	t.Parallel()

	got := Render(&mirror.Plan{}, Options{Title: "Mirror changes"})
	if !strings.HasPrefix(got, "### Mirror changes\n") {
		t.Errorf("Render() title = %q", strings.SplitN(got, "\n", 2)[0])
	}
}
