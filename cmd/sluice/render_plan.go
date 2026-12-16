// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 Donald Gifford

package main

import (
	"bytes"
	"fmt"
	"io"
	"os"

	"github.com/spf13/cobra"

	"github.com/donaldgifford/sluice/internal/planmd"
)

// newRenderPlanCmd wires render-plan: plan --json in, Markdown out. It
// reads only the JSON contract, never the manifest or the bucket, so the
// plan-comment action can render a plan produced anywhere.
func newRenderPlanCmd() *cobra.Command {
	var (
		title    string
		maxBytes int
		outPath  string
	)
	cmd := &cobra.Command{
		Use:   "render-plan [FILE]",
		Short: "Render plan --json as Markdown for a PR comment or job summary",
		Long: "render-plan reads a plan --json document from FILE, or from stdin\n" +
			"when FILE is omitted or \"-\", and writes Markdown: one table per\n" +
			"provider and the same summary line as the human plan. Output\n" +
			"larger than --max-bytes drops whole providers from the end and\n" +
			"says how many were left out.",
		Args: cobra.MaximumNArgs(1),
	}
	cmd.Flags().StringVar(&title, "title", planmd.DefaultTitle, "heading for the rendered plan")
	cmd.Flags().IntVar(&maxBytes, "max-bytes", planmd.DefaultMaxBytes, "maximum output size in bytes")
	cmd.Flags().StringVar(&outPath, "out", "", "write to this file instead of stdout")

	cmd.RunE = func(cmd *cobra.Command, args []string) error {
		in := cmd.InOrStdin()
		if len(args) == 1 && args[0] != "-" {
			data, err := os.ReadFile(args[0])
			if err != nil {
				return fmt.Errorf("reading plan: %w", err)
			}
			in = bytes.NewReader(data)
		}
		md, err := renderPlanMarkdown(in, planmd.Options{Title: title, MaxBytes: maxBytes})
		if err != nil {
			return err
		}
		return writeOutput(cmd, []byte(md), outPath)
	}
	return cmd
}

// renderPlanMarkdown decodes a plan --json document and renders it.
func renderPlanMarkdown(r io.Reader, opts planmd.Options) (string, error) {
	p, err := planmd.Decode(r)
	if err != nil {
		return "", err
	}
	return planmd.Render(p, opts), nil
}
