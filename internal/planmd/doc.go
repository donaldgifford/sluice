// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 Donald Gifford

// Package planmd renders a sluice plan as GitHub-flavored Markdown for a
// pull request comment or a job summary.
//
// The input is the plan --json contract (docs/schemas/plan.schema.json),
// decoded strictly so a field the renderer does not know is an error
// rather than a silently missing row. The output has one table per
// provider, with add, remove (yank), and platform-add rows, and the same
// summary line as the human plan. An empty plan renders a distinct
// "no changes" body.
//
// GitHub rejects comments over 65,536 characters. [Render] keeps the
// output within [Options.MaxBytes] by dropping whole providers from the
// end and saying how many were left out; the summary line, which comes
// first, always reports the full plan.
package planmd
