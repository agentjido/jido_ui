defmodule Jido.UI.Persistence do
  @moduledoc """
  Lifecycle boundary for persisted UI Snapshots.

  This module owns portable Snapshot rules and recovery order. A host adapter
  implements `Jido.UI.Persistence.Adapter` and owns database operations only.
  """

  alias Jido.UI.Persistence.Adapter
  alias Jido.UI.Snapshot

  @type adapter :: module() | {module(), Adapter.configuration()}
  @type application_view :: Adapter.application_view()
  @type snapshot_view :: Adapter.snapshot_view()
  @type opener :: (map(), String.t() -> {:ok, map()} | {:error, term()})

  @doc "Ensures that the application and its code-owned golden Snapshot exist."
  @spec ensure_application(adapter(), String.t(), map()) ::
          {:ok, application_view()} | {:error, term()}
  def ensure_application(adapter, id, golden_document)
      when is_binary(id) and byte_size(id) > 0 and is_map(golden_document) do
    with {:ok, snapshot} <- Snapshot.decode(golden_document),
         :ok <- matching_application(id, snapshot.application_id),
         {:ok, _stored} <- put_snapshot(adapter, golden_document) do
      ensure_application_pointer(adapter, id, snapshot.id)
    end
  end

  def ensure_application(_adapter, _id, _golden_document),
    do: {:error, :invalid_ui_application}

  @doc "Fetches one application pointer record through the adapter."
  @spec fetch_application(adapter(), String.t()) ::
          {:ok, application_view()} | {:error, term()}
  def fetch_application(adapter, id) when is_binary(id) and byte_size(id) > 0 do
    call(adapter, :fetch_application, [id])
  end

  def fetch_application(_adapter, _id), do: {:error, :ui_application_not_found}

  @doc "Validates and inserts one immutable Snapshot document."
  @spec put_snapshot(adapter(), map(), keyword()) ::
          {:ok, snapshot_view()} | {:error, term()}
  def put_snapshot(adapter, document, opts \\ [])

  def put_snapshot(adapter, document, opts) when is_map(document) and is_list(opts) do
    if Keyword.keyword?(opts) do
      with {:ok, annotations} <- annotations(opts),
           {:ok, snapshot} <- Snapshot.decode(document) do
        find_or_insert_snapshot(adapter, snapshot, document, annotations)
      end
    else
      {:error, :invalid_ui_persistence_options}
    end
  end

  def put_snapshot(_adapter, _document, _opts), do: {:error, :invalid_ui_snapshot}

  @doc "Fetches one immutable Snapshot record through the adapter."
  @spec fetch_snapshot(adapter(), String.t()) :: {:ok, snapshot_view()} | {:error, term()}
  def fetch_snapshot(adapter, id) when is_binary(id) and byte_size(id) > 0 do
    call(adapter, :fetch_snapshot, [id])
  end

  def fetch_snapshot(_adapter, _id), do: {:error, :ui_snapshot_not_found}

  @doc "Activates a stored Snapshot after an optimistic revision check."
  @spec activate(adapter(), String.t(), String.t(), pos_integer()) ::
          {:ok, application_view()} | {:error, term()}
  def activate(adapter, application_id, snapshot_id, expected_revision)
      when is_binary(application_id) and byte_size(application_id) > 0 and
             is_binary(snapshot_id) and byte_size(snapshot_id) > 0 and
             is_integer(expected_revision) and expected_revision > 0 do
    with {:ok, application} <- fetch_application(adapter, application_id),
         :ok <- matching_revision(application, expected_revision),
         {:ok, snapshot} <- fetch_snapshot(adapter, snapshot_id),
         :ok <- matching_application(application_id, snapshot.application_id) do
      call(adapter, :activate_snapshot, [
        application_id,
        snapshot_id,
        application.active_snapshot_id,
        expected_revision
      ])
    end
  end

  def activate(_adapter, _application_id, _snapshot_id, _expected_revision),
    do: {:error, :invalid_ui_activation}

  @doc "Resolves a route through active, last-good, stored golden, and code golden Snapshots."
  @spec resolve(adapter(), String.t() | application_view(), String.t(), map(), opener()) ::
          {:ok, map()} | {:error, term()}
  def resolve(adapter, application_id, route_id, code_golden_document, open_snapshot)
      when is_binary(application_id) do
    with {:ok, application} <- fetch_application(adapter, application_id) do
      resolve(adapter, application, route_id, code_golden_document, open_snapshot)
    end
  end

  def resolve(
        adapter,
        %{id: application_id} = application,
        route_id,
        code_golden_document,
        open_snapshot
      )
      when is_binary(application_id) and is_binary(route_id) and is_map(code_golden_document) and
             is_function(open_snapshot, 2) do
    candidates =
      [
        {:active, application.active_snapshot_id},
        {:last_good, application.last_good_snapshot_id},
        {:golden, application.golden_snapshot_id}
      ]
      |> Enum.uniq_by(&elem(&1, 1))

    case open_candidates(adapter, candidates, route_id, open_snapshot) do
      {:ok, opened} ->
        {:ok, Map.put(opened, :application, application)}

      {:error, _reason} ->
        open_code_golden(application, code_golden_document, route_id, open_snapshot)
    end
  end

  def resolve(_adapter, _application, _route_id, _document, _open_snapshot),
    do: {:error, :invalid_ui_resolution}

  @doc "Opens one stored candidate without changing the active pointer."
  @spec preview(adapter(), application_view(), String.t(), String.t(), opener()) ::
          {:ok, map()} | {:error, term()}
  def preview(adapter, %{id: application_id} = application, snapshot_id, route_id, open_snapshot)
      when is_binary(application_id) and is_binary(snapshot_id) and is_binary(route_id) and
             is_function(open_snapshot, 2) do
    with {:ok, stored} <- fetch_snapshot(adapter, snapshot_id),
         :ok <- matching_application(application_id, stored.application_id),
         {:ok, opened} <- open_snapshot.(stored.document, route_id) do
      {:ok,
       opened
       |> Map.put(:source, :preview)
       |> Map.put(:stored_snapshot, stored)
       |> Map.put(:application, application)}
    end
  end

  def preview(_adapter, _application, _snapshot_id, _route_id, _open_snapshot),
    do: {:error, :invalid_ui_preview}

  defp ensure_application_pointer(adapter, id, golden_snapshot_id) do
    case fetch_application(adapter, id) do
      {:ok, %{golden_snapshot_id: ^golden_snapshot_id} = application} ->
        {:ok, application}

      {:ok, _application} ->
        call(adapter, :set_golden_snapshot, [id, golden_snapshot_id])

      {:error, :ui_application_not_found} ->
        insert_application(adapter, id, golden_snapshot_id)

      {:error, _reason} = error ->
        error
    end
  end

  defp insert_application(adapter, id, snapshot_id) do
    attrs = %{
      id: id,
      golden_snapshot_id: snapshot_id,
      active_snapshot_id: snapshot_id,
      last_good_snapshot_id: snapshot_id,
      revision: 1
    }

    case call(adapter, :insert_application, [attrs]) do
      {:error, :ui_application_exists} -> ensure_application_pointer(adapter, id, snapshot_id)
      result -> result
    end
  end

  defp find_or_insert_snapshot(adapter, snapshot, document, annotations) do
    case fetch_snapshot(adapter, snapshot.id) do
      {:ok, stored} ->
        matching_snapshot(snapshot, document, stored)

      {:error, :ui_snapshot_not_found} ->
        insert_snapshot(adapter, snapshot, document, annotations)

      {:error, _reason} = error ->
        error
    end
  end

  defp insert_snapshot(adapter, snapshot, document, annotations) do
    attrs = %{
      id: snapshot.id,
      application_id: snapshot.application_id,
      document: document,
      digest: snapshot.digest,
      annotations: annotations
    }

    case call(adapter, :insert_snapshot, [attrs]) do
      {:error, :ui_snapshot_exists} ->
        with {:ok, stored} <- fetch_snapshot(adapter, snapshot.id),
             do: matching_snapshot(snapshot, document, stored)

      result ->
        result
    end
  end

  defp matching_snapshot(snapshot, document, stored) do
    case stored do
      %{digest: digest, document: ^document} when digest == snapshot.digest ->
        {:ok, stored}

      _stored ->
        {:error, :ui_snapshot_conflict}
    end
  end

  defp open_candidates(adapter, candidates, route_id, open_snapshot) do
    Enum.reduce_while(candidates, {:error, :no_usable_ui_snapshot}, fn {source, id}, _result ->
      result =
        with {:ok, stored} <- fetch_snapshot(adapter, id),
             {:ok, opened} <- open_snapshot.(stored.document, route_id) do
          {:ok, opened |> Map.put(:source, source) |> Map.put(:stored_snapshot, stored)}
        end

      case result do
        {:ok, opened} -> {:halt, {:ok, opened}}
        {:error, _reason} -> {:cont, {:error, :no_usable_ui_snapshot}}
      end
    end)
  end

  defp open_code_golden(application, document, route_id, open_snapshot) do
    with {:ok, opened} <- open_snapshot.(document, route_id) do
      {:ok,
       opened
       |> Map.put(:source, :code_golden)
       |> Map.put(:stored_snapshot, nil)
       |> Map.put(:application, application)}
    end
  end

  defp annotations(opts) do
    case Keyword.get(opts, :annotations, %{}) do
      annotations when is_map(annotations) -> {:ok, annotations}
      _annotations -> {:error, :invalid_ui_snapshot_annotations}
    end
  end

  defp matching_application(id, id), do: :ok
  defp matching_application(_expected, _actual), do: {:error, :ui_application_mismatch}

  defp matching_revision(%{revision: revision}, revision), do: :ok
  defp matching_revision(_application, _revision), do: {:error, :stale_ui_revision}

  defp call(adapter, operation, args) do
    with {:ok, module, configuration} <- normalize_adapter(adapter) do
      apply(module, operation, [configuration | args])
    end
  end

  defp normalize_adapter({module, configuration}) when is_atom(module),
    do: {:ok, module, configuration}

  defp normalize_adapter(module) when is_atom(module), do: {:ok, module, nil}
  defp normalize_adapter(_adapter), do: {:error, :invalid_ui_persistence_adapter}
end
