defmodule Jido.UI.Builder.State do
  @moduledoc "The persistent state owned by one UI Builder Agent."

  alias Jido.Joi
  alias Jido.UI.Release

  @statuses ["idle", "drafting", "invalid", "valid", "frozen"]

  @schema Joi.object(
            %{
              status: Joi.enum(@statuses) |> Joi.default("idle"),
              build: Joi.map() |> Joi.default(%{}),
              proposal_revision: Joi.integer() |> Joi.min(0) |> Joi.default(0),
              draft: Joi.map() |> Joi.default(%{}),
              definition: Joi.map() |> Joi.nullable() |> Joi.default(nil),
              diagnostics: Joi.list(Joi.map()) |> Joi.default([]),
              release: Joi.struct(Release) |> Joi.nullable() |> Joi.default(nil),
              releases:
                Joi.map(Joi.string() |> Joi.min(1), Joi.struct(Release)) |> Joi.default(%{}),
              active_release_id: Joi.string() |> Joi.nullable() |> Joi.default(nil)
            },
            unrecognized_keys: :error
          )

  @doc "Returns the Builder Agent state schema."
  @spec schema() :: Joi.schema()
  def schema, do: @schema

  @doc "Returns the supported draft lifecycle states."
  @spec statuses() :: [String.t()]
  def statuses, do: @statuses
end
