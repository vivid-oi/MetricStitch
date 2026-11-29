# Compatibility and registry distribution

Release version: **0.4.0**. Registry publication, GitHub releases and Git tags
are separate operations; publishing a module does not create a GitHub release.

## Publication evidence

`vivid-oi/metricstitch@0.4.0` was published on 2026-11-30 (Asia/Taipei) from
Git commit `d33c9ce392d89a27dc0b71f3746c851a09a98a39`. The registry manifest reports
SHA-256 `5461a31bfec64324f2f56e2cdedd5a44d9759851d72cc25d79330bac1a288c4a`.
The post-publication check downloaded that version into a standalone temporary
module, matched `state_diff.mbt`, `replay_audit.mbt` and `pkg.generated.mbti`, and
compiled and ran the public consumer on Wasm, Wasm-GC and JavaScript. This is
registry installation evidence; it does not assert a byte-identical comparison
of every archive entry. The repository verification script materializes the
dependency with `moon check` before inspecting those files; `moon tree` alone
resolves metadata without downloading the dependency source.

## Contracts

- This release adds logical checkpoint diffs and paired replay audits.
  These are opt-in APIs/commands; checkpoint/session formats, strict conversion
  and the existing ordinal-only `stream-export` behavior remain unchanged.

- Public signatures are generated in `pkg.generated.mbti`. 0.2.0 adds APIs;
  `State::apply*`, `process_otlp`, `validate_otlp`, `Diagnostic` and
  `StitchError::Invalid(String)` retain their existing signatures and behavior.
  CLI `check` JSON adds a `code` field; consumers must allow that additive field.
- 0.4.0 adds disjoint state reattachment, explicit histogram coarsening, bounded
  NDJSON sessions, pending-gap reports and optional cumulative OTLP compaction.
  Existing strict processing, reorder output grouping and checkpoint formats
  retain their previous behavior. Replay sessions have a separate version 1
  envelope; their record ordinals are exact decimal strings. They authenticate
  neither input prefixes nor checkpoint/delivery correspondence. Compaction is
  explicit and optional, preserving point order and empty-container content.
- Core checkpoint versions 1 (integer), 2 (Double) and 3 (Histogram) remain
  readable. Version 4 adds exponential state; `BufferedPoint::Exponential` requires
  downstream exhaustive matches to be extended. Indexes are derived data and are not serialized. New buffer
  checkpoints use their own version 1 envelope and include every pending delta.
- Unknown fields/versions and unsupported data are refused, not silently
  discarded. Receipts/checkpoints are trusted local artifacts, not authenticated
  proofs. Retain original artifacts when upgrading.
- Before 1.0, changes to public contracts must be explicit in the changelog;
  breaking API or checkpoint changes require a new minor version and migration
  instructions. Patch versions are for compatible corrections. No compatibility
  with arbitrary future MoonBit toolchains is promised.

## Verified matrix

CI pins MoonBit 0.10.19+bee578715 (compiler and core). The pure core is tested on
Wasm, Wasm-GC, JS, and actual native Linux/macOS/Windows runs. The async CLI and
replay run on Wasm and the three native operating systems. The separate
Collector job pins core Collector 0.166.0, verifies the official asset SHA-256,
and asserts its real OTLP/HTTP receiver/file exporter results. This is one
Collector configuration, not universal backend compatibility.

## Prepare and inspect an archive

```sh
moon fmt --check
moon info
git diff --exit-code -- '*.mbti'
moon check --target all --deny-warn
moon package --list
moon run checks/package.mbtx
```

The final command packages `_build/publish/vivid-oi-metricstitch-0.4.0.zip`,
rejects leaked build/cache artifacts, checks licenses/interfaces, extracts it
into a fresh temporary workspace, runs its core tests, and builds an independent
consumer against the extracted library. It requires `tar` on Windows and `unzip`
on Unix. Optional arguments select a Moon executable and target:
`moon run checks/package.mbtx -- moon js`.
Temporary cleanup is confined to the originally resolved unique directory.

The archive excludes the repository-only consumer workspace and nested build
outputs. Packaging is repeatable from the same source, but byte-for-byte archive
reproducibility is not claimed. The CI package job uploads the verified zip,
identified by the workflow's source commit. Native jobs also test an extracted
archive and its consumer on all three OSes. A registry installation has not
been tested until an actual registry publication exists.

## Verify the registry artifact

After publication, from the repository root run:

```sh
moon run checks/registry.mbtx
```

The check creates a standalone temporary module outside this workspace, resolves
`vivid-oi/metricstitch@0.4.0` from the registry, checks the new feature files and
generated interface against the reviewed source, then builds and runs the public
consumer on Wasm, Wasm-GC and JavaScript. It has no `moon.work`, local dependency
path or source override. It needs network access and Node.js for the JS run.
An existing registry download cache may be used by Moon; this check does not
claim to purge unrelated global caches. Temporary cleanup stays confined to the
originally resolved unique directory.

Publication is a separate operation: verify registry account/namespace and version
availability, review `moon publish --dry-run` with the intended toolchain, then
publish only with authorization. Verify the registry artifact by installing it
from a clean module. Never substitute a workspace dependency for that evidence.
