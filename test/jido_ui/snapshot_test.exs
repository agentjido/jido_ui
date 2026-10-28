defmodule Jido.UI.SnapshotTest do
  use ExUnit.Case, async: true

  alias Jido.UI.{Release, Snapshot}
  alias Jido.UI.Catalog.Basic

  test "a Snapshot freezes, opens, and verifies routed Releases" do
    release = release("customers", "/title")

    assert {:ok, snapshot} =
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
               build_id: "golden-v1",
               catalog: Basic,
               source: %{"kind" => "test"}
             )

    assert {:ok, document} = Snapshot.encode(snapshot)
    assert {:ok, decoded} = Snapshot.decode(document)
    assert decoded.id == snapshot.id

    assert {:ok, opened} = Snapshot.open(document, "customers", catalog: Basic)
    assert opened.release.id == release.id
    assert opened.definition.name == "customers"
  end

  test "a Snapshot detects changed routed content" do
    assert {:ok, snapshot} =
             Snapshot.freeze(
               [
                 %{
                   id: "customers",
                   path: "/customers",
                   label: "Customers",
                   release: release("customers", "/title")
                 }
               ],
               application_id: "test/crud",
               build_id: "golden-v1",
               catalog: Basic
             )

    assert {:ok, document} = Snapshot.encode(snapshot)
    changed = put_in(document, ["metadata", "changed"], true)

    assert {:error, %Jido.UI.Error{code: :snapshot_digest_mismatch}} = Snapshot.decode(changed)
  end

  test "a Snapshot accepts string-keyed route maps" do
    release = release("customers", "/title")

    assert {:ok, snapshot} =
             Snapshot.freeze(
               %{
                 "customers" => %{
                   "id" => "customers",
                   "path" => "/customers",
                   "label" => "Customers",
                   "release" => release
                 }
               },
               application_id: "test/crud",
               build_id: "golden-v1",
               catalog: Basic
             )

    assert snapshot.routes["customers"].id == "customers"
  end

  defp release(name, binding) do
    definition =
      Jido.UI.define!(
        %{
          name: name,
          catalog: Basic.catalog().id,
          root: "root",
          nodes: %{
            "root" => %{
              component: "text",
              props: %{"text" => Jido.UI.bind(binding)}
            }
          }
        },
        catalog: Basic
      )

    {:ok, release} =
      Release.freeze(definition,
        application_id: "test/crud",
        build_id: "golden-v1/#{name}",
        catalog: Basic
      )

    release
  end
end
