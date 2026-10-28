defmodule Jido.UI.PersistenceTest do
  use ExUnit.Case, async: true

  alias Jido.UI.{Persistence, Release, Snapshot}
  alias Jido.UI.Catalog.Basic
  alias Jido.UI.Persistence.ETS

  setup do
    server = start_supervised!(ETS)
    %{adapter: ETS.adapter(server)}
  end

  test "the ETS adapter stores immutable Snapshots and activates by revision", %{
    adapter: adapter
  } do
    golden_document = snapshot_document("golden", "Golden")
    candidate_document = snapshot_document("candidate", "Candidate")

    assert {:ok, application} =
             Persistence.ensure_application(adapter, "test/crud", golden_document)

    assert application.revision == 1
    assert application.active_snapshot_id == golden_document["id"]

    assert {:ok, repeated} =
             Persistence.ensure_application(adapter, "test/crud", golden_document)

    assert repeated == application

    assert {:ok, stored} =
             Persistence.put_snapshot(adapter, candidate_document,
               annotations: %{evaluation: %{"status" => "passed"}}
             )

    assert stored.annotations.evaluation["status"] == "passed"

    assert {:ok, activated} =
             Persistence.activate(adapter, "test/crud", candidate_document["id"], 1)

    assert activated.revision == 2
    assert activated.active_snapshot_id == candidate_document["id"]
    assert activated.last_good_snapshot_id == golden_document["id"]

    assert {:error, :stale_ui_revision} =
             Persistence.activate(adapter, "test/crud", golden_document["id"], 1)
  end

  test "resolution falls back from an unavailable active Snapshot", %{adapter: adapter} do
    golden_document = snapshot_document("golden", "Golden")
    candidate_document = snapshot_document("candidate", "Candidate")
    open_snapshot = &Snapshot.open(&1, &2, catalog: Basic)

    assert {:ok, application} =
             Persistence.ensure_application(adapter, "test/crud", golden_document)

    assert {:ok, _stored} = Persistence.put_snapshot(adapter, candidate_document)

    assert {:ok, application} =
             Persistence.activate(adapter, application.id, candidate_document["id"], 1)

    assert {:ok, preview} =
             Persistence.preview(
               adapter,
               application,
               candidate_document["id"],
               "customers",
               open_snapshot
             )

    assert preview.source == :preview

    unavailable_active = %{application | active_snapshot_id: "missing-snapshot"}

    assert {:ok, resolved} =
             Persistence.resolve(
               adapter,
               unavailable_active,
               "customers",
               golden_document,
               open_snapshot
             )

    assert resolved.source == :last_good
    assert resolved.snapshot.id == golden_document["id"]
  end

  test "the ETS adapter makes activation revision checks atomic", %{adapter: adapter} do
    golden_document = snapshot_document("golden", "Golden")
    first_document = snapshot_document("first", "First")
    second_document = snapshot_document("second", "Second")

    assert {:ok, application} =
             Persistence.ensure_application(adapter, "test/crud", golden_document)

    assert {:ok, _stored} = Persistence.put_snapshot(adapter, first_document)
    assert {:ok, _stored} = Persistence.put_snapshot(adapter, second_document)

    results =
      [first_document["id"], second_document["id"]]
      |> Task.async_stream(
        &Persistence.activate(adapter, application.id, &1, application.revision),
        ordered: false
      )
      |> Enum.map(fn {:ok, result} -> result end)

    assert Enum.count(results, &match?({:ok, %{revision: 2}}, &1)) == 1
    assert Enum.count(results, &match?({:error, :stale_ui_revision}, &1)) == 1
  end

  defp snapshot_document(build_id, title) do
    definition =
      Jido.UI.define!(
        %{
          name: "customers",
          catalog: Basic.catalog().id,
          root: "root",
          nodes: %{"root" => %{component: "text", props: %{"text" => title}}}
        },
        catalog: Basic
      )

    {:ok, release} =
      Release.freeze(definition,
        application_id: "test/crud",
        build_id: build_id,
        catalog: Basic
      )

    {:ok, snapshot} =
      Snapshot.freeze(
        [
          %{
            id: "customers",
            path: "/customers",
            label: "Customers",
            release: release
          }
        ],
        application_id: "test/crud",
        build_id: build_id,
        catalog: Basic,
        source: %{"kind" => build_id}
      )

    {:ok, document} = Snapshot.encode(snapshot)
    document
  end
end
