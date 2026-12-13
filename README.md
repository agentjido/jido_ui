# Jido UI

> [!WARNING]
> **Development has moved to [Jidoka UI](https://github.com/agentjido/jidoka_ui).**
> This standalone repository is for historical reference. There was no Hex release.
>
> Replace `:jido_ui` with `:jidoka_ui` and use `Jidoka.UI` for components and
> programmable UI. Change `Jido.UI.Catalog` to `Jidoka.UI.SurfaceCatalog`.
> `Jidoka.UI.Catalog` lists component owners and support levels.
> Keep existing v1 documents, catalog IDs and event names.
>
> Use [revision 9b68365](https://github.com/agentjido/jidoka_ui/commit/9b683654ddd866cb4c8d575aed03ba65ae54b2c0)
> or a compatible successor. The `v0.6.0` tag predates the combined API.
> Follow the [migration and rollback guide](https://github.com/agentjido/jidoka_ui/blob/9b683654ddd866cb4c8d575aed03ba65ae54b2c0/docs/guides/programmable-ui.md#choose-a-provider).

The following documentation describes the original Jido UI API for Jido V3.

## Original installation

This example shows the Git dependency for the standalone package.

```elixir
defp deps do
  [
    {:jido_ui, github: "agentjido/jido_ui", branch: "release/v3"}
  ]
end
```

Use a sibling path during Jido V3 development:

```elixir
defp deps do
  [
    {:jido_ui, path: "../jido_ui"}
  ]
end
```

This branch uses consolidated Jido at commit
`c5852ce01d3426b25cde1913c53fbfd4401598de`. Jido owns Action, Signal, and AI.
Do not add separate `jido_action`, `jido_signal`, or `jido_ai` providers.
The package uses Zoi 0.19. It does not need a direct Runic dependency.

This is a breaking runtime migration. Replace `Jido.Agent.Ref` with
`Jido.Agent.Address`. Create durable Agents with `Jido.create_agent/4`, then
activate them with `Jido.activate_agent/3`. Calls return `TurnResult`; read
committed state with `Jido.AgentServer.snapshot/2`. Use `agent_revision` for
Region revisions. The persistence revision is a separate storage value.
Definition, Release, and Snapshot wire formats stay at version 1.

The Git dependency is reproducible and portable. Hex publication is blocked
while this package needs a Git dependency. See
[the migration record](docs/jido-v3-migration.md) for checks and limits.

Then fetch and compile it:

```sh
mix deps.get
mix compile
```

It separates authored UI structure from Agent runtime ownership:

```text
DSL | Map | JSON
        |
        v
    Definition
        |
        v
   Jido Flow
        |
        v
    Projection
        |
   Agent commits
        |
        v
      Region  <--- Agent.Address and revision
        |
        v
      Surface <--- topology of Agent-owned Regions
        |
        +--- LiveView
        +--- text
        +--- future protocol adapters
```

## Main values

- `Jido.UI.Definition` is portable authored structure. It has Nodes, data
  bindings, and stable Intent capability IDs.
- `Jido.UI.Projection` combines a Definition with Agent state. A Flow can
  produce it. It has no Agent Address or revision.
- `Jido.UI.Region` adds the trusted Agent Address and committed revision.
- `Jido.UI.Surface` composes a root Region and child Regions as one view.
- `Jido.UI.Catalog` owns component schemas and maps capability IDs to trusted
  Signal types.
- `Jido.UI.Release` freezes one Definition for one runtime route.
- `Jido.UI.Snapshot` freezes a set of routed Releases as one versioned UI.
- `Jido.UI.Persistence` owns Snapshot bootstrap, activation, and recovery.
- `Jido.UI.Persistence.Adapter` defines the small host storage contract.
- `Jido.UI.Persistence.ETS` provides non-durable local storage.

A model can write a Definition or help a Flow produce a Projection. It cannot
select an arbitrary Signal type. Only the trusted Catalog can do this.

## Dynamic application boundary

Use a Snapshot when one generated UI has more than one route. A Snapshot pins
the exact Catalog and all routed Releases under one digest:

```elixir
{:ok, snapshot} =
  Jido.UI.Snapshot.freeze(routes,
    application_id: "my_app/admin",
    build_id: build_id,
    catalog: MyApp.UICatalog,
    source: %{"kind" => "generated"}
  )

{:ok, document} = Jido.UI.Snapshot.encode(snapshot)
```

The host application owns these items:

- the database resources and migrations;
- the active, last-good, and golden Snapshot pointers;
- the approved data resources and actions;
- generation policy, model calls, repair, and approval;
- the LiveView routes and product components.

`jido_ui` owns these items:

- portable Definition, Release, Snapshot, Region, and Surface values;
- digest and Catalog checks;
- interaction routing to trusted Signal types;
- renderer contracts and the LiveView adapter.

Keep Ash and Ecto outside this package. An Ash host can implement
`Jido.UI.Persistence.Adapter` with its own Resources:

```elixir
defmodule MyApp.UIPersistence.Ash do
  @behaviour Jido.UI.Persistence.Adapter

  def fetch_application(config, id), do: raise("host storage")
  def insert_application(config, attrs), do: raise("host storage")
  def set_golden_snapshot(config, id, snapshot_id), do: raise("host storage")
  def activate_snapshot(config, id, snapshot_id, last_good_id, expected_revision),
    do: raise("host storage")
  def fetch_snapshot(config, id), do: raise("host storage")
  def insert_snapshot(config, attrs), do: raise("host storage")
end
```

Use the built-in ETS adapter for tests and local examples:

```elixir
children = [{Jido.UI.Persistence.ETS, name: MyApp.UIMemory}]
adapter = Jido.UI.Persistence.ETS.adapter(MyApp.UIMemory)

{:ok, application} =
  Jido.UI.Persistence.ensure_application(adapter, "my_app/admin", golden_document)
```

The ETS adapter loses all data when its process stops. Use a host adapter for
durable storage. A shared Ash adapter can live in `ash_jido`. An application
can keep a local Ash adapter until that integration is ready.

Do not give a UI generator direct access to Ash modules. Give it a portable
allow list that contains stable resource, action, and field IDs. The host maps
these IDs to exact Ash Domains, Resources, and actions. Reject every ID that is
not in this map.

Use this recovery order at runtime:

```text
active Snapshot -> last-good Snapshot -> stored golden Snapshot -> code golden Snapshot
```

Validate and freeze generated UI before activation. Store application data in
separate Resources. A UI revision or rollback must not change that data.

## Application integration

Use this data path in a host application:

```text
trusted Catalog + authored Definition
                  |
                  v
          freeze Release once
                  |
                  v
          store Release document
                  |
                  v
   open -> project Agent state -> Region -> Surface
                  |
                  v
          renderer adapter
```

The database stores the immutable Release document. The Jido Agent owns the
current data and revision. LiveView renders the resulting Surface. Do not run
the authoring or freeze path during a LiveView mount.

Start with the built-in Catalog or return an application Catalog from one
trusted module:

```elixir
defmodule MyApp.UICatalog do
  @catalog Jido.UI.Catalog.Basic.catalog()

  def catalog, do: @catalog
end
```

Define the stable UI structure with the Spark DSL:

```elixir
defmodule MyApp.StatusView do
  use Jido.UI,
    name: "status",
    catalog: MyApp.UICatalog

  ui do
    root "root"
    node "root", "stack", children: ["title", "status"]
    node "title", "heading", props: %{"text" => "Current state", "level" => 1}
    node "status", "text", props: %{"text" => bind("/status")}
  end
end
```

Freeze the Definition as a Release. Then publish routed Releases as one
Snapshot:

```elixir
{:ok, release} =
  Jido.UI.Release.freeze(MyApp.StatusView.definition(),
    application_id: "my_app/status",
    build_id: build_id,
    catalog: MyApp.UICatalog
  )

{:ok, snapshot} =
  Jido.UI.Snapshot.freeze(
    [%{id: "status", path: "/status", label: "Status", release: release}],
    application_id: "my_app/status",
    build_id: build_id,
    catalog: MyApp.UICatalog,
    source: %{"kind" => "golden"}
  )

{:ok, golden_document} = Jido.UI.Snapshot.encode(snapshot)

{:ok, application} =
  Jido.UI.Persistence.ensure_application(
    persistence_adapter,
    "my_app/status",
    golden_document
  )
```

Resolve and open the active route before projection. Persistence tries the
active, last-good, stored golden, and code golden Snapshots in that order:

```elixir
def status_surface(application, golden_document, agent_state, agent_ref, revision) do
  open_snapshot =
    &Jido.UI.Snapshot.open(&1, &2, catalog: MyApp.UICatalog)

  with {:ok, opened} <-
         Jido.UI.Persistence.resolve(
           persistence_adapter,
           application,
           "status",
           golden_document,
           open_snapshot
         ),
       {:ok, projection} <- Jido.UI.project(opened.definition, agent_state),
       {:ok, region} <-
         Jido.UI.instantiate(projection,
           id: "status",
           owner: agent_ref,
           revision: revision,
           catalog: MyApp.UICatalog
         ),
       {:ok, surface} <- Jido.UI.Surface.compose("status", region) do
    {:ok, %{snapshot: opened.snapshot, surface: surface}}
  end
end
```

The LiveView is only an adapter:

```elixir
def mount(_params, _session, socket) do
  with {:ok, result} <-
         MyApp.UI.status_surface(agent_state(), agent_ref(), revision()) do
    {:ok, assign(socket, result)}
  end
end
```

```heex
<Jido.UI.LiveView.surface surface={@surface} />
```

Keep these boundaries in the host application:

- The store owns database access and returns plain maps.
- The Builder path creates and freezes Releases.
- The runtime path opens only the active Release.
- The Agent state and committed revision produce one Region.
- A view service composes Regions into one Surface.
- LiveView receives a complete Surface and does not read the database directly.

## APEX-style Builder Agent

The Builder Agent separates editable UI metadata from a stable runtime
release. It follows the useful APEX pattern without making the database the UI
runtime.

```text
Jidoka harness -> candidate -> Builder Agent -> diagnostics
                       ^             |
                       |             v
                    repair       frozen Release -> active pointer
```

The Jidoka harness owns model selection, prompts, tools, and retry policy.
`jido_ui` owns Definition validation, persistent build state, release content,
and activation.

```elixir
context = Jido.UI.Builder.catalog_context!(MyApp.UICatalog)

{:ok, signal} =
  Jido.UI.Builder.start_signal(%{
    application_id: "jidoka/session",
    goal: "Design a UI for this session",
    catalog: MyApp.UICatalog.catalog().id,
    source: %{"session_id" => session_id},
    source_state_revision: revision
  })

{:ok, %Jido.AgentServer.TurnResult{status: :committed}} =
  Jido.call(MyApp.Jido, builder_address, signal, context: context)
{:ok, server} = Jido.resolve_agent(MyApp.Jido, builder_address)
%{agent: builder} = Jido.AgentServer.snapshot(server)

packet = Jido.UI.Builder.authoring_packet!(builder.state, MyApp.UICatalog)
candidate = jidoka_harness.(packet)

{:ok, signal} = Jido.UI.Builder.propose_signal(candidate)
{:ok, %Jido.AgentServer.TurnResult{status: :committed}} =
  Jido.call(MyApp.Jido, builder_address, signal, context: context)
{:ok, server} = Jido.resolve_agent(MyApp.Jido, builder_address)
%{agent: builder} = Jido.AgentServer.snapshot(server)
```

Repeat the last three lines while `builder.state.status == "invalid"`. When
the status is `"valid"`, send `freeze_signal/1` and then
`activate_signal/1`. Runtime code reads only the active `Jido.UI.Release`.
The authoring packet includes an `output_schema` for the complete candidate.
It contains only component and capability data that the model can select. It
does not contain trusted Signal types.

Each Release pins the exact Catalog content and the complete Definition
document. Use the strict wire functions at a direct database or message
boundary:

```elixir
{:ok, document} = Jido.UI.Release.encode(release)
{:ok, release} = Jido.UI.Release.decode(document)

{:ok, json} = Jido.UI.Release.encode_json(release)
{:ok, release} = Jido.UI.Release.decode_json(json)
```

Decode checks the wire format and the content digest. Pass the runtime Catalog
to `Release.definition/2`. This also checks the stored Catalog digest before
the Definition is projected.

For the normal database load path, prefer the one-pass operation:

```elixir
{:ok, release, definition} =
  Jido.UI.Release.open(document, catalog: MyApp.UICatalog)
```

Use `decode/1` and `definition/2` separately only when the caller needs the
Release and Definition at different times.

The Builder Agent uses the Jido instance persistence profile. A host selects
one Store and codec for all Agents in that instance. This package tests the
core ETS Store. External adapters must implement the current
`Jido.Persistence.Store` contract before use:

```elixir
{:ok, _instance} =
  Jido.start(name: MyApp.Jido, namespace: "my_app/ui",
    persistence: {Jido.Persistence.ETS, table: :my_app_ui_agents})
{:ok, builder_address} = Jido.agent_address(MyApp.Jido, "builder")
{:ok, ^builder_address} =
  Jido.create_agent(MyApp.Jido, builder_address, Jido.UI.Builder.Agent)
{:ok, server} = Jido.activate_agent(MyApp.Jido, builder_address)
:ok = Jido.AgentServer.await_ready(server)
```

The core ETS Store loses data when the BEAM stops. Use a durable Store for
restart recovery. Do not pass per-Agent persistence options. An Address is an
identity value; it does not prove authorization. The host must authorize each
interaction. A snapshot after a call can include a later concurrent Turn.
Serialize writers when one exact Turn result must map to one UI view.

## DSL

```elixir
defmodule MyApp.WorkspaceView do
  use Jido.UI,
    id: "views/workspace",
    name: "workspace",
    catalog: MyApp.UICatalog

  ui do
    root "root"

    node "root", "stack", children: ["title", region("worker"), "continue"]
    node "title", "heading", props: %{"text" => bind("/title"), "level" => 1}

    node "continue", "button",
      props: %{"label" => "Continue"},
      events: %{"activate" => "continue"}

    intent "continue",
      capability: "workspace.continue",
      input: %{"mode" => bind("/mode")}
  end
end
```

The DSL returns the same `Jido.UI.Definition` value as Map and JSON authoring:

```elixir
definition = MyApp.WorkspaceView.definition()
```

## Map and JSON

```elixir
{:ok, definition} =
  Jido.UI.define(
    %{
      name: "status",
      catalog: "jido.ui.basic/v1",
      root: "root",
      nodes: %{
        "root" => %{
          component: "text",
          props: %{"text" => Jido.UI.bind("/status")}
        }
      }
    },
    catalog: Jido.UI.Catalog.Basic
  )

catalog = Jido.Catalog.new!([])

{:ok, document} =
  Jido.Codec.encode(definition,
    codec: Jido.UI.Authoring.Codec,
    catalog: catalog
  )
```

Applications can register `Jido.UI.Authoring.Codec` through normal Jido Discovery.

## Flow production

The default Flow normalizes the Definition and produces a Projection:

```elixir
{:ok, %{projection: projection}} =
  Jido.Exec.run(Jido.UI.Projection.Flow, %{
    definition: definition,
    data: %{"status" => "Ready"}
  })
```

An application can replace this Flow with a domain Flow. A model call can be
one Action in that Flow. Rendering does not run the Flow.

## Agent boundary and topology

Add the trusted runtime boundary only after the Agent state commit:

```elixir
region =
  Jido.UI.instantiate!(projection,
    id: "workspace",
    owner: agent_ref,
    revision: committed_revision,
    catalog: MyApp.UICatalog
  )

surface =
  Jido.UI.Surface.compose!(
    "workspace-screen",
    region,
    child_regions
  )
```

Each Region keeps its own owner and revision. The Surface does not copy a root
owner or root revision.

## Rendering and interactions

LiveView keeps three concepts separate:

- `Jido.UI.Catalog` defines semantic component properties and trusted actions.
- `Jido.UI.LiveView.ComponentSet` maps those semantic components to HEEx markup.
- `Jido.UI.LiveView.Theme` adds trusted classes and presentation attributes.

This means a theme cannot change interaction routing or the authored UI data.
A ComponentSet can use the same Theme with different Catalog capabilities.

Set the application-wide LiveView defaults in configuration:

```elixir
config :jido_ui, Jido.UI.LiveView,
  components: MyApp.LiveComponents,
  theme: MyApp.Theme
```

```elixir
{:ok, text} =
  Jido.UI.Renderer.Text.render(surface, catalog: MyApp.UICatalog.catalog())
```

```heex
<Jido.UI.LiveView.surface
  surface={@surface}
  theme_overrides={%{
    regions: %{"brew" => %{"class" => "warm-panel"}},
    nodes: %{"brew" => %{"refresh" => %{"class" => "quiet-action"}}}
  }}
/>
```

The configured `theme` is the global Theme selection. A surface can still pass
`theme` or `components` to replace a default. `theme_overrides` adds
presentation attributes to the surface, a Region, a component type, or one
Node. Local classes extend the global classes. Renderer-owned IDs and event
attributes remain protected.

The built-in DaisyUI adapter emits DaisyUI and Tailwind classes. The host
application must install DaisyUI and load its CSS:

```heex
<Jido.UI.LiveView.surface
  surface={@surface}
  components={MyApp.LiveComponents}
  theme={{Jido.UI.LiveView.Theme.DaisyUI, name: "cupcake"}}
/>
```

A ComponentSet declares the renderer-independent Catalog that it implements:

```elixir
defmodule MyApp.LiveComponents do
  @behaviour Jido.UI.LiveView.ComponentSet

  def catalog, do: MyApp.UICatalog.catalog()

  def render(assigns) do
    Jido.UI.LiveView.Components.Basic.render(assigns)
  end
end
```

The module DSL uses Spark. Spark validates declarations and keeps source
metadata. Its internal compiler lowers Spark entities through the same
`Jido.UI.define/2` path used by maps and JSON.

`Jido.UI.Interaction.route/3` checks the selected Region revision. It returns
the Region owner and a Signal that uses the trusted Catalog event.

## Local development

```sh
mix deps.get
mix quality
mix apex_builder
mix lifecycle
mix demo
# or run the standalone file directly
elixir examples/demo.exs
```

The APEX builder example shows the Jidoka harness boundary, one failed
proposal, repair, freeze, and activation. It does not call an AI model. The
lifecycle example also projects a release and routes one UI interaction.

The demo uses Phoenix Playground and listens on `http://127.0.0.1:4174` by
default.

See [ARCHITECTURE.md](ARCHITECTURE.md) for package boundaries and module roles.
