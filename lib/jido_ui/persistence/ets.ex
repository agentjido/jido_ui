defmodule Jido.UI.Persistence.ETS do
  @moduledoc """
  In-memory ETS adapter for UI Snapshots and application pointers.

  Use this adapter for tests, examples, and local processes that do not need
  durable storage. All data is lost when the adapter process stops.
  """

  use GenServer

  @behaviour Jido.UI.Persistence.Adapter

  @type server :: GenServer.server()

  @doc "Starts one isolated in-memory persistence adapter."
  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, :ok, Keyword.take(opts, [:name]))
  end

  @doc "Returns the persistence adapter reference for a running server."
  @spec adapter(server()) :: {module(), server()}
  def adapter(server), do: {__MODULE__, server}

  @impl Jido.UI.Persistence.Adapter
  def fetch_application(server, id),
    do: GenServer.call(server, {:fetch, :applications, id})

  @impl Jido.UI.Persistence.Adapter
  def insert_application(server, %{id: id} = attrs),
    do: GenServer.call(server, {:insert, :applications, id, Map.put_new(attrs, :enabled, true)})

  @impl Jido.UI.Persistence.Adapter
  def set_golden_snapshot(server, id, snapshot_id),
    do: GenServer.call(server, {:set_golden, id, snapshot_id})

  @impl Jido.UI.Persistence.Adapter
  def activate_snapshot(server, id, snapshot_id, last_good_id, expected_revision) do
    GenServer.call(
      server,
      {:activate, id, snapshot_id, last_good_id, expected_revision}
    )
  end

  @impl Jido.UI.Persistence.Adapter
  def fetch_snapshot(server, id), do: GenServer.call(server, {:fetch, :snapshots, id})

  @impl Jido.UI.Persistence.Adapter
  def insert_snapshot(server, %{id: id} = attrs),
    do: GenServer.call(server, {:insert, :snapshots, id, attrs})

  @impl GenServer
  def init(:ok) do
    {:ok,
     %{
       applications: :ets.new(:jido_ui_applications, [:set, :private]),
       snapshots: :ets.new(:jido_ui_snapshots, [:set, :private])
     }}
  end

  @impl GenServer
  def handle_call({:fetch, collection, id}, _from, state) do
    table = Map.fetch!(state, collection)
    {:reply, fetch(table, collection, id), state}
  end

  def handle_call({:insert, collection, id, value}, _from, state) do
    table = Map.fetch!(state, collection)

    reply =
      if :ets.insert_new(table, {id, value}) do
        {:ok, value}
      else
        {:error, exists_error(collection)}
      end

    {:reply, reply, state}
  end

  def handle_call({:set_golden, id, snapshot_id}, _from, state) do
    reply =
      update_application(state.applications, id, fn application ->
        {:ok, Map.put(application, :golden_snapshot_id, snapshot_id)}
      end)

    {:reply, reply, state}
  end

  def handle_call(
        {:activate, id, snapshot_id, last_good_id, expected_revision},
        _from,
        state
      ) do
    reply =
      update_application(state.applications, id, fn application ->
        if application.revision == expected_revision do
          {:ok,
           %{
             application
             | active_snapshot_id: snapshot_id,
               last_good_snapshot_id: last_good_id,
               revision: application.revision + 1
           }}
        else
          {:error, :stale_ui_revision}
        end
      end)

    {:reply, reply, state}
  end

  defp fetch(table, collection, id) do
    case :ets.lookup(table, id) do
      [{^id, value}] -> {:ok, value}
      [] -> {:error, not_found_error(collection)}
    end
  end

  defp update_application(table, id, change) do
    case fetch(table, :applications, id) do
      {:ok, application} ->
        case change.(application) do
          {:ok, updated} ->
            true = :ets.insert(table, {id, updated})
            {:ok, updated}

          {:error, _reason} = error ->
            error
        end

      {:error, _reason} = error ->
        error
    end
  end

  defp not_found_error(:applications), do: :ui_application_not_found
  defp not_found_error(:snapshots), do: :ui_snapshot_not_found
  defp exists_error(:applications), do: :ui_application_exists
  defp exists_error(:snapshots), do: :ui_snapshot_exists
end
