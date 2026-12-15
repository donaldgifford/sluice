// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 Donald Gifford

package main

import (
	"bytes"
	"context"
	"encoding/json"
	"os"
	"path/filepath"
	"testing"

	"github.com/santhosh-tekuri/jsonschema/v6"
)

// planSchemaPath is the published plan --json contract.
var planSchemaPath = filepath.Join("..", "..", "docs", "schemas", "plan.schema.json")

func compilePlanSchema(t *testing.T) *jsonschema.Schema {
	t.Helper()

	f, err := os.Open(planSchemaPath)
	if err != nil {
		t.Fatalf("opening schema: %v", err)
	}
	defer f.Close()

	doc, err := jsonschema.UnmarshalJSON(f)
	if err != nil {
		t.Fatalf("parsing schema: %v", err)
	}
	c := jsonschema.NewCompiler()
	if err := c.AddResource(planSchemaPath, doc); err != nil {
		t.Fatalf("adding schema: %v", err)
	}
	s, err := c.Compile(planSchemaPath)
	if err != nil {
		t.Fatalf("compiling schema: %v", err)
	}
	return s
}

func decodeInstance(t *testing.T, data []byte) any {
	t.Helper()

	v, err := jsonschema.UnmarshalJSON(bytes.NewReader(data))
	if err != nil {
		t.Fatalf("decoding plan JSON: %v", err)
	}
	return v
}

// TestPlanJSONMatchesSchema validates real plan --json output against
// the published schema, so a change to the JSON that the schema does
// not describe fails here.
func TestPlanJSONMatchesSchema(t *testing.T) {
	t.Parallel()

	schema := compilePlanSchema(t)
	tests := []struct {
		name   string
		bucket *fakeBucket
	}{
		{name: "every action kind", bucket: driftedBucket()},
		{name: "no changes", bucket: syncedBucket()},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			t.Parallel()

			var out bytes.Buffer
			err := runPlan(context.Background(), loadPlanManifest(t), tt.bucket, planOpts{jsonOut: true}, &out)
			if err != nil {
				t.Fatalf("runPlan() unexpected error: %v", err)
			}
			if err := schema.Validate(decodeInstance(t, out.Bytes())); err != nil {
				t.Errorf("plan --json does not match %s:\n%v\noutput:\n%s", planSchemaPath, err, out.Bytes())
			}
		})
	}
}

// TestPlanSchemaRejectsDrift proves the schema is strict enough to
// catch the changes that would break a consumer.
func TestPlanSchemaRejectsDrift(t *testing.T) {
	t.Parallel()

	schema := compilePlanSchema(t)
	tests := []struct {
		name string
		doc  map[string]any
	}{
		{
			name: "missing category",
			doc:  map[string]any{"add": []any{}, "remove": []any{}},
		},
		{
			name: "unknown top-level key",
			doc:  map[string]any{"add": []any{}, "remove": []any{}, "add_platform": []any{}, "replace": []any{}},
		},
		{
			name: "renamed field",
			doc: map[string]any{"add": []any{map[string]any{
				"provider": "registry.terraform.io/hashicorp/aws", "version": "6.3.0", "platform": []any{"linux_amd64"},
			}}, "remove": []any{}, "add_platform": []any{}},
		},
		{
			name: "null category",
			doc:  map[string]any{"add": nil, "remove": []any{}, "add_platform": []any{}},
		},
		{
			name: "unqualified provider",
			doc: map[string]any{"add": []any{}, "remove": []any{map[string]any{
				"provider": "hashicorp/aws", "version": "6.1.0",
			}}, "add_platform": []any{}},
		},
		{
			name: "empty platform list",
			doc: map[string]any{"add": []any{}, "remove": []any{}, "add_platform": []any{map[string]any{
				"provider": "registry.terraform.io/hashicorp/aws", "version": "6.1.0", "platforms": []any{},
			}}},
		},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			t.Parallel()

			data, err := json.Marshal(tt.doc)
			if err != nil {
				t.Fatalf("marshalling: %v", err)
			}
			if err := schema.Validate(decodeInstance(t, data)); err == nil {
				t.Errorf("schema accepted %s", data)
			}
		})
	}
}
