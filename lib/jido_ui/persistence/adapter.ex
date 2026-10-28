defmodule Jido.UI.Persistence.Adapter do
  @moduledoc """
  Database adapter contract for published UI Snapshots.

  The adapter performs atomic storage operations. `Jido.UI.Persistence` owns
  Snapshot validation, bootstrap, activation policy, and fallback recovery.

  The first callback argument is adapter configuration. It is `nil` when the
  caller supplies an adapter module and the second element when the caller
  supplies `{module, configuration}`.
  """

  @type configuration :: term()

  @type application_view :: %{
          required(:id) => String.t(),
          required(:golden_snapshot_id) => String.t(),
          required(:active_snapshot_id) => String.t(),
          required(:last_good_snapshot_id) => String.t(),
          required(:revision) => pos_integer(),
          optional(atom()) => term()
        }

  @type application_attrs :: %{
          required(:id) => String.t(),
          required(:golden_snapshot_id) => String.t(),
          required(:active_snapshot_id) => String.t(),
          required(:last_good_snapshot_id) => String.t(),
          required(:revision) => pos_integer()
        }

  @type snapshot_view :: %{
          required(:id) => String.t(),
          required(:application_id) => String.t(),
          required(:document) => map(),
          required(:digest) => String.t(),
          optional(atom()) => term()
        }

  @type snapshot_attrs :: %{
          required(:id) => String.t(),
          required(:application_id) => String.t(),
          required(:document) => map(),
          required(:digest) => String.t(),
          required(:annotations) => map()
        }

  @doc "Fetches one application pointer record."
  @callback fetch_application(configuration(), String.t()) ::
              {:ok, application_view()} | {:error, :ui_application_not_found | term()}

  @doc "Inserts one application pointer record."
  @callback insert_application(configuration(), application_attrs()) ::
              {:ok, application_view()} | {:error, :ui_application_exists | term()}

  @doc "Changes the golden pointer without changing the active pointer."
  @callback set_golden_snapshot(configuration(), String.t(), String.t()) ::
              {:ok, application_view()} | {:error, term()}

  @doc "Atomically activates one Snapshot when the revision matches."
  @callback activate_snapshot(
              configuration(),
              String.t(),
              String.t(),
              String.t(),
              pos_integer()
            ) ::
              {:ok, application_view()} | {:error, :stale_ui_revision | term()}

  @doc "Fetches one immutable Snapshot record."
  @callback fetch_snapshot(configuration(), String.t()) ::
              {:ok, snapshot_view()} | {:error, :ui_snapshot_not_found | term()}

  @doc "Inserts one immutable Snapshot record."
  @callback insert_snapshot(configuration(), snapshot_attrs()) ::
              {:ok, snapshot_view()} | {:error, :ui_snapshot_exists | term()}
end
