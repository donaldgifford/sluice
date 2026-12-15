// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 Donald Gifford

package main

import (
	"log/slog"
	"os"

	"github.com/spf13/cobra"

	"github.com/donaldgifford/sluice/internal/publish"
)

// newApplyCmd wires apply: read → diff → confirm → fetch/verify/sign
// → ordered conditional publish.
func newApplyCmd() *cobra.Command {
	cmd := &cobra.Command{
		Use:   "apply",
		Short: "Reconcile the mirror bucket to match the manifest",
		Args:  cobra.NoArgs,
	}
	cf := addConfigFlags(cmd)
	bf := addBackendFlags(cmd)
	autoApprove := cmd.Flags().Bool("auto-approve", false, "skip the interactive confirmation")
	jsonOut := cmd.Flags().Bool("json", false, "emit the machine-readable plan (requires --auto-approve)")
	cosignKey := cmd.Flags().String("cosign-key", "",
		"cosign key reference (KMS URI or file); empty uses keyless OIDC")
	commit := cmd.Flags().String("authorizing-commit", os.Getenv("GITHUB_SHA"),
		"commit recorded in attestations (defaults to $GITHUB_SHA)")
	allowUnversioned := cmd.Flags().Bool("allow-unversioned-backend", false,
		"proceed on backends without conditional writes/versioning (degraded mode)")
	attestRun := cmd.Flags().Bool("attest-run", false,
		"write a cosign-attested run record under _meta/runs/ (requires --auto-approve)")
	runID := cmd.Flags().String("run-id", defaultRunID(),
		"run record key (defaults to $GITHUB_RUN_ID-$GITHUB_RUN_ATTEMPT)")
	runURL := cmd.Flags().String("run-url", defaultRunURL(),
		"CI run URL recorded in the run record (defaults from the GitHub Actions environment)")
	repository := cmd.Flags().String("run-repository", os.Getenv("GITHUB_REPOSITORY"),
		"repository recorded in the run record (defaults to $GITHUB_REPOSITORY)")

	cmd.RunE = func(cmd *cobra.Command, _ []string) error {
		m, err := cf.load()
		if err != nil {
			return err
		}
		if err := bf.apply(m); err != nil {
			return err
		}
		b, err := newBucket(cmd.Context(), m)
		if err != nil {
			return err
		}
		fetch, err := newPolicyFetcher(m)
		if err != nil {
			return err
		}
		deps := applyDeps{
			bucket: b,
			fetch:  fetch,
			signer: publish.NewSigner(*cosignKey, *commit),
			log:    slog.Default(),
		}
		opts := applyOpts{
			autoApprove:      *autoApprove,
			jsonOut:          *jsonOut,
			allowUnversioned: *allowUnversioned,
			attest: runAttestOpts{
				enabled:    *attestRun,
				runID:      *runID,
				runURL:     *runURL,
				repository: *repository,
				commit:     *commit,
			},
		}
		return runApply(cmd.Context(), m, deps, &opts, cmd.InOrStdin(), cmd.OutOrStdout())
	}
	return cmd
}

// defaultRunID is $GITHUB_RUN_ID-$GITHUB_RUN_ATTEMPT, so a re-run
// attempt keeps its own record; empty outside GitHub Actions.
func defaultRunID() string {
	id := os.Getenv("GITHUB_RUN_ID")
	if id == "" {
		return ""
	}
	if attempt := os.Getenv("GITHUB_RUN_ATTEMPT"); attempt != "" {
		return id + "-" + attempt
	}
	return id
}

// defaultRunURL links the GitHub Actions run; empty outside it.
func defaultRunURL() string {
	server, repo, id := os.Getenv("GITHUB_SERVER_URL"), os.Getenv("GITHUB_REPOSITORY"), os.Getenv("GITHUB_RUN_ID")
	if server == "" || repo == "" || id == "" {
		return ""
	}
	return server + "/" + repo + "/actions/runs/" + id
}
