# Renovate wiring for a sluice mirror

Two self-contained Renovate configs, one for each direction of the version flow.
Neither extends an org preset beyond `config:recommended`, so you can copy them
as they are.

| File              | Goes in                                        | Direction                               |
| ----------------- | ---------------------------------------------- | --------------------------------------- |
| `governance.json` | the governance repo's `renovate.json`          | inflow: upstream registry → approval PR |
| `consumer.json`   | each Terraform/OpenTofu repo's `renovate.json` | outflow: mirror → consumer PR           |

## Inflow: `governance.json`

A regex custom manager reads every `approved-providers/*.hcl` file. Each
`provider "<hostname>/<namespace>/<type>"` block is one dependency:

- the block label gives the provider address: the hostname becomes the
  `registryUrl` (`https://<hostname>`) and `<namespace>/<type>` the
  `packageName`, looked up with the `terraform-provider` datasource. A block for
  `registry.opentofu.org/hashicorp/time` is checked against the OpenTofu
  registry, not the default one.
- the **last** entry of `versions = [...]` is the current value, so list the
  versions in ascending order.
- a new upstream version is **appended**: `autoReplaceStringTemplate` rewrites
  `"3.2.3"]` to `"3.2.3", "3.2.4"]`. The list is an allowlist, not a pin, so an
  approval never removes a version. Removing one is a deliberate, hand-written
  PR (a yank).

Each new version is its own PR, labelled `provider-approval`. The plan-comment
action shows exactly what merging it publishes.

A multi-line list keeps its earlier lines; the appended entry lands on the line
of the last one (`"3.6.2", "3.6.3"]`). `terraform fmt` does not format sluice
manifests, so reflow by hand if you care.

## Outflow: `consumer.json`

A `customDatasource` reads a provider's `index.json` straight from the mirror
and turns the keys of its `versions` object into releases:

```jsonata
{"releases": [$keys(versions).{"version": $}]}
```

Two package rules redirect `terraform-provider` lookups (from the built-in
`terraform` manager) to that datasource, one per upstream registry hostname, so
Renovate can only propose versions the mirror already serves. A version yanked
from the mirror disappears from `index.json` and stops being proposed.

Replace `https://mirror.example.com` with the mirror's base URL: the same URL
your `.terraformrc` `network_mirror` block uses.

## Reachability

The outflow datasource reads the mirror over HTTPS on every Renovate run.

- **Mend's hosted Renovate cannot reach a VPC-only bucket.** If the mirror is
  only reachable from inside your network (the default IMPL-0003 bucket policy),
  run Renovate self-hosted on a runner that can read it, for example the same
  VPC runners that run `terraform init`.
- If the mirror needs credentials, add a `hostRules` entry for its hostname;
  don't widen the bucket policy for Renovate.
- Inflow has no such constraint: it reads the public upstream registries.

## Testing it locally

The `fixtures/` directory has a manifest (`governance/`), a consumer
(`consumer/`), and a canned mirror (`mirror/`) serving `hashicorp/null` 3.2.2
and 3.2.3.

```bash
# Both configs are valid
renovate-config-validator --strict governance.json consumer.json

# Inflow: proposes upstream versions newer than each list's last entry
cd fixtures/governance
RENOVATE_CONFIG_FILE=../../governance.json LOG_LEVEL=debug \
  renovate --platform=local --dry-run=lookup

# Outflow: serve the canned mirror, point the datasource at it, and expect
# only 3.2.3 for hashicorp/null
python3 -m http.server -d ../mirror 8000 &
cd ../consumer
sed 's#https://mirror.example.com#http://localhost:8000#' ../../consumer.json >/tmp/consumer.json
RENOVATE_CONFIG_FILE=/tmp/consumer.json LOG_LEVEL=debug \
  renovate --platform=local --dry-run=lookup
```

Delete `3.2.3` from the fixture `index.json` and rerun the outflow lookup: there
is no update left to propose.
