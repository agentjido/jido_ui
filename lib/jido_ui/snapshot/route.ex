defmodule Jido.UI.Snapshot.Route do
  @moduledoc "One stable route in a frozen UI Snapshot."

  alias Jido.UI.{Error, Release}

  @fields %{
    id: Zoi.string() |> Zoi.min(1),
    path: Zoi.string() |> Zoi.min(1),
    label: Zoi.string() |> Zoi.min(1),
    release: Zoi.struct(Release)
  }
  @schema Zoi.struct(__MODULE__, @fields, unrecognized_keys: :error)
  @attrs_schema Zoi.map(@fields, unrecognized_keys: :error)

  @type t :: unquote(Zoi.type_spec(@schema))
  @enforce_keys Zoi.Struct.enforce_keys(@schema)
  defstruct Zoi.Struct.struct_fields(@schema)

  @doc "Returns the route schema."
  @spec schema() :: Zoi.schema()
  def schema, do: @schema

  @doc "Creates one Snapshot route."
  @spec new(t() | map() | keyword()) :: {:ok, t()} | {:error, Error.t()}
  def new(%__MODULE__{} = route), do: validate(route)
  def new(attrs) when is_list(attrs), do: attrs |> Map.new() |> new()

  def new(attrs) when is_map(attrs) and not is_struct(attrs) do
    with {:ok, attrs} <- Jido.UI.JSON.normalize_object(attrs, Map.keys(@fields)),
         {:ok, release} <- normalize_release(Map.get(attrs, :release)),
         {:ok, route} <- parse(Map.put(attrs, :release, release)),
         {:ok, route} <- validate(route) do
      {:ok, route}
    end
  end

  def new(value), do: invalid(%{value: value})

  @doc "Validates one Snapshot route."
  @spec validate(term()) :: {:ok, t()} | {:error, Error.t()}
  def validate(%__MODULE__{} = route) do
    with {:ok, route} <- parse(route),
         :ok <- path(route.path),
         {:ok, _release} <- Release.validate(route.release) do
      {:ok, route}
    end
  end

  def validate(value), do: invalid(%{value: value})

  defp normalize_release(%Release{} = release), do: {:ok, release}
  defp normalize_release(value) when is_map(value), do: Release.decode(value)
  defp normalize_release(value), do: invalid(%{release: value})

  defp parse(value) do
    schema = if is_struct(value, __MODULE__), do: @schema, else: @attrs_schema

    case Zoi.parse(schema, value) do
      {:ok, %__MODULE__{} = route} -> {:ok, route}
      {:ok, parsed} -> {:ok, struct!(__MODULE__, parsed)}
      {:error, issues} -> invalid(%{issues: issues})
    end
  end

  defp path(<<"/", _rest::binary>>), do: :ok
  defp path(value), do: invalid(%{path: value})

  defp invalid(details) do
    {:error, Error.new(:invalid_snapshot_route, "Snapshot route is invalid", details: details)}
  end
end
