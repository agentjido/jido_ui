defmodule Jido.UI.AuthoringTest do
  use ExUnit.Case, async: true

  alias Jido.UI.{Definition, Projection}
  alias Jido.UI.Authoring.Codec
  alias JidoUITest.Fixtures

  test "Definition JSON uses the shared Jido Codec entry point" do
    definition = Fixtures.root_definition()
    catalog = Jido.Catalog.new!([])

    assert {:ok, document} =
             Jido.Codec.encode(definition, codec: Codec, catalog: catalog)

    assert document["type"] == "jido.ui.definition"
    assert document["intents"]["continue"]["capability"] == "workspace.continue"
    refute Map.has_key?(document["intents"]["continue"], "event")

    assert {:ok, decoded} =
             Jido.Codec.decode(document, codec: Codec, catalog: catalog)

    assert %Definition{} = decoded
    assert decoded == definition
  end

  test "the current Codec returns issues for malformed Definition documents" do
    opts = [codec: Codec, catalog: Jido.Catalog.new!([])]
    assert {:ok, document} = Jido.Codec.encode(Fixtures.root_definition(), opts)
    malformed = put_in(document, ["nodes", "title", "children"], "invalid")

    assert {:error, [%Jido.Codec.Issue{code: :invalid_document}]} =
             Jido.Codec.decode(malformed, opts)

    assert {:error, [%Jido.Codec.Issue{} | _]} = Jido.Codec.decode(%{"type" => "bad"}, opts)
  end

  test "the default Jido Flow produces a Projection" do
    assert {:ok, %{projection: projection}} =
             Jido.Exec.run(Jido.UI.Projection.Flow, %{
               definition: Fixtures.root_definition(),
               data: %{"title" => "Flow view", "selection" => "remote"}
             })

    assert %Projection{} = projection
    assert projection.data["title"] == "Flow view"
  end
end
