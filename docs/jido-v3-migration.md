# Consolidated Jido V3 migration

This package remains an unsupported experiment. This migration gives no
support or stability guarantee.

## Starting state

- Date: 2026-11-14 (America/Chicago).
- Origin: `git@github.com:agentjido/jido_ui.git`.
- Branch: `release/v3`.
- HEAD: `62f4e190c6000b0a4d73ded7dfd0454e9c09730f`.
- One worktree. Worktree and index were clean before work.
- No package `docs/ROLE.md` was present.
- Dependencies had broken sibling paths and separate Action/Signal providers.
- Resolution and initial checks used a temporary copy made from Git HEAD.
  No pull, rebase, branch switch, stage, commit, push, or external write was used.

## Compatibility boundary

The exact core revision is `c5852ce01d3426b25cde1913c53fbfd4401598de`.
GitHub `agentjido/jido` branch `release/v3` returned this SHA on 2026-11-14.
The manifest and lock use this full Git revision. No sibling core path is used.

This is a breaking runtime migration:

- Region ownership uses `Jido.Agent.Address`, including namespace and partition.
- The instance owns persistence. Create a durable record before activation.
- Runtime calls return `TurnResult`. A committed status permits a Snapshot read.
- Region revisions use `agent_revision`, not the storage persistence revision.
- A Snapshot after a call can contain a later concurrent Turn. Examples use one
  writer. Hosts must control concurrent writers when exact correspondence matters.
- Builder stored-state schemas use `Jido.Joi` to prevent field stripping.
- Flow steps bind context with `ctx <- context()`.
- The Definition codec implements `Jido.Codec.Contract`. Callers use
  `Jido.Codec` with an explicit core Catalog and codec.
- Definition, Release, and Snapshot documents remain version 1. Their document
  fields and digest algorithms are unchanged. No historical external database
  was available for a data migration check.
- An Address is not authorization. Hosts must authorize interactions. Catalog
  routing, accepted values, protected input, and stale Region checks remain.

The package does not restore removed APIs in core. Ash and other repositories
are unchanged. An external persistence adapter must implement the current core
Store contract. No external adapter compatibility is claimed.

## Dependency graph

Direct runtime dependencies:

| Dependency | Source or constraint | Resolved version |
| --- | --- | --- |
| jido | Git full revision above | 3.0.0-beta.2 |
| jason | ~> 1.4 | 1.4.5 |
| spark | ~> 2.7 | 2.7.9 |
| zoi | ~> 0.19.0 | 0.19.0 |
| phoenix_live_view | ~> 1.2.0 | 1.2.13 |

The development dependency is ExDoc. The unused direct Bandit dependency
was removed. The standalone demo selects its server through Phoenix Playground.
The lock file records all transitive dependencies. Core brings Runic 0.1.0-alpha.13, ReqLLM 1.30.0, and
LLMDB 2026.11.2. Core owns `Jido`, `Jido.Action`, `Jido.Signal`, and `Jido.AI`.
There are no separate Action, Signal, or AI providers, dependency overrides,
or direct Runic calls in this package.

The first resolution reported a pre-existing Bandit 1.14.0 advisory. The
final package graph does not include Bandit or Thousand Island. The standalone
demo resolved Bandit 1.14.1 separately. No production deployment was changed.

## Validation

Use the package's exact
`.formatter.exs`. Its `quality` alias runs format, compile, and tests. This
package has no Credo configuration, Credo dependency, coverage threshold,
or GitHub Actions workflow. `/private/tmp/.credo.exs` exists but is not used
by any selected command. No checks or assertions were weakened.

## Consumers and release order

A workspace scan of `mix.exs` and `mix.lock` files found no external local
consumer of `jido_ui`. Internal Builder tests and lifecycle examples are the
consumer checks. This scan cannot find private remote applications, dynamic
loading, or manifests outside the workspace. Ash, Jidoka, and external storage
adapters were not tested. No live model or provider call was made.

Required release order: publish consolidated core first. Then replace this
package's pinned Git source with a compatible published core constraint and
repeat the checks. Only then can a Hex package be built. Finally migrate host
applications to the Address, TurnResult, Snapshot, and instance Store APIs.
Publication and release are outside this task.

## Final results

Verdict: self-checked local candidate. The package checks pass. Hex package
publication remains blocked by the Git dependency. The final core branch
recheck returned the same pinned SHA. No core source was changed.

The final checks ran from the original package root with the checked manifest
and lock copied from isolated resolution. No dependency update ran over the
modified original worktree. Fetched sources and build output were copied as
ignored local directories.

| Command or check | Result |
| --- | --- |
| `mix format --check-formatted` | Pass |
| `mix compile --warnings-as-errors` | Pass; all 43 package source files compiled |
| `mix test` | Pass; 38 tests, 0 failures |
| `mix quality` | Pass; 38 tests, 0 failures |
| `mix apex_builder` | Pass; invalid proposal, repair, freeze, activation |
| `mix lifecycle` | Pass; persisted Builder, projection, routed interaction, stale rejection |
| `mix docs --warnings-as-errors` | Pass; HTML, Markdown, and EPUB generated |
| `mix hex.build` | Blocked; Git dependency `jido` is excluded by Hex |
| `mix deps.tree` | Pass; one consolidated core provider and no direct Runic |
| Module ownership check | Pass; core owns Jido, Action, Signal, and AI; no duplicate BEAM filenames |
| Standalone `elixir examples/demo.exs` | Pass in temporary copy; HTTP 200, expected heading and Region routing attributes |
| `git diff --check` | Pass |

The demo served static data on loopback port 4174 and was stopped after the
HTTP check. Browser clicks, layout, and accessibility were not checked. Tests
cover LiveView markup and text rendering. Other checks cover malformed Address
and codec values, exact partition identity, stale Region revisions, protected
Catalog input, committed Builder revisions, stop/activation recovery, Snapshot
fallback and activation conflicts, and Release/Snapshot digest verification.

No historical external stored values or BEAM restart with a durable Store were
tested. The core ETS Store is sufficient for activation recovery in these
checks. It is not durable across BEAM restarts. No live model calls, paid
evaluations, or production data changes occurred.

Candidate SHA-256 below covers the sorted changed file paths and bytes, with
NUL separators. It excludes this result record:

`aaf5a416f8fd343e85a02a116c6486bb34dbdf1d9e33be8335e596dbc05d10cd`

## Changed files

- `AGENTS.md`
- `ARCHITECTURE.md`
- `README.md`
- `examples/apex_builder.exs`
- `examples/demo.exs`
- `examples/lifecycle/README.md`
- `examples/lifecycle/runtime.exs`
- `lib/jido_ui.ex`
- `lib/jido_ui/agent/projector.ex`
- `lib/jido_ui/authoring/codec.ex`
- `lib/jido_ui/builder.ex`
- `lib/jido_ui/builder/freeze_flow.ex`
- `lib/jido_ui/builder/propose_flow.ex`
- `lib/jido_ui/builder/state.ex`
- `lib/jido_ui/interaction.ex`
- `lib/jido_ui/region.ex`
- `lib/jido_ui/release.ex`
- `mix.exs`
- `mix.lock`
- `test/jido_ui/authoring_test.exs`
- `test/jido_ui/builder_test.exs`
- `test/jido_ui/runtime_test.exs`
- `test/support/fixtures.ex`
- `docs/jido-v3-migration.md`

At the initial handoff, all changes were unstaged, uncommitted, and unpushed.

## Closeout on 2026-11-14

The user approved commit and push after the parent repeated `mix quality`
(38 tests, no failures), `mix lifecycle`, and `git diff --check`. The parent
will record the delivery commit and remote verification in the retained
workspace closeout report. Hex delivery still needs a released Jido dependency.
