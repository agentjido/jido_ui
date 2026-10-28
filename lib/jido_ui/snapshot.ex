defmodule Jido.UI.Snapshot do
  @moduledoc "An immutable, content-verified set of routed UI Releases."

  alias Jido.UI.{Catalog, Error, JSON, Release}
  alias Jido.UI.Snapshot.Route

  @document_type "jido.ui.snapshot"
  @document_vsn 1
  @wire_keys ~w(
    type vsn id digest application_id build_id catalog catalog_digest
    routes source metadata
  )
  @digest_schema Zoi.string() |> Zoi.regex(~r/\A[0-9a-f]{64}\z/)
  @fields %{
    id: Zoi.string() |> Zoi.min(1),
    digest: @digest_schema,
    application_id: Zoi.string() |> Zoi.min(1),
    build_id: Zoi.string() |> Zoi.min(1),
    catalog: Zoi.string() |> Zoi.min(1),
    catalog_digest: @digest_schema,
    routes: Zoi.map(Zoi.string() |> Zoi.min(1), Zoi.struct(Route)),
    source: Zoi.map() |> Zoi.default(%{}),
    metadata: Zoi.map() |> Zoi.default(%{})
  }
  @schema Zoi.struct(__MODULE__, @fields, unrecognized_keys: :error)
  @attrs_schema Zoi.map(@fields, unrecognized_keys: :error)

  @type t :: unquote(Zoi.type_spec(@schema))
  @enforce_keys Zoi.Struct.enforce_keys(@schema)
  defstruct Zoi.Struct.struct_fields(@schema)

  @doc "Returns the Snapshot schema."
  @spec schema() :: Zoi.schema()
  def schema, do: @schema

  @doc "Freezes routed Releases as one immutable Snapshot."
  @spec freeze(map() | [Route.t() | map()], keyword()) ::
          {:ok, t()} | {:error, Exception.t()}
  def freeze(routes, opts) when is_list(opts) do
    if Keyword.keyword?(opts) do
      with {:ok, application_id} <- required_option(opts, :application_id),
           {:ok, build_id} <- required_option(opts, :build_id),
           {:ok, catalog} <- required_catalog(opts),
           {:ok, routes} <- normalize_routes(routes),
           :ok <- snapshot_routes(routes, application_id, catalog.id, catalog.digest),
           source <- Keyword.get(opts, :source, %{}),
           metadata <- Keyword.get(opts, :metadata, %{}),
           :ok <- JSON.validate(source, [:source]),
           :ok <- JSON.validate(metadata, [:metadata]),
           attrs <- %{
             application_id: application_id,
             build_id: build_id,
             catalog: catalog.id,
             catalog_digest: catalog.digest,
             routes: routes,
             source: source,
             metadata: metadata
           },
           {:ok, content_digest} <- attrs |> content_artifact() |> digest_artifact(),
           id <- Keyword.get(opts, :id, "snapshot-#{String.slice(content_digest, 0, 16)}"),
           attrs <- Map.put(attrs, :id, id),
           {:ok, digest} <- attrs |> artifact() |> digest_artifact(),
           {:ok, snapshot} <- new(Map.put(attrs, :digest, digest)) do
        {:ok, snapshot}
      end
    else
      invalid(:invalid_options, "Snapshot options must be a keyword list", %{options: opts})
    end
  end

  def freeze(_routes, opts) do
    invalid(:invalid_options, "Snapshot options must be a keyword list", %{options: opts})
  end

  @doc "Creates and verifies one Snapshot."
  @spec new(t() | map() | keyword()) :: {:ok, t()} | {:error, Exception.t()}
  def new(%__MODULE__{} = snapshot), do: validate(snapshot)
  def new(attrs) when is_list(attrs), do: attrs |> Map.new() |> new()

  def new(attrs) when is_map(attrs) and not is_struct(attrs) do
    with {:ok, attrs} <- JSON.normalize_object(attrs, Map.keys(@fields)),
         {:ok, routes} <- normalize_routes(Map.get(attrs, :routes)),
         {:ok, snapshot} <- parse_attrs(Map.put(attrs, :routes, routes)),
         {:ok, snapshot} <- validate(snapshot) do
      {:ok, snapshot}
    end
  end

  def new(value), do: invalid(:invalid_snapshot, "Snapshot is invalid", %{value: value})

  @doc "Validates one Snapshot and every routed Release."
  @spec validate(term()) :: {:ok, t()} | {:error, Exception.t()}
  def validate(%__MODULE__{} = snapshot) do
    with {:ok, snapshot} <- parse(snapshot),
         :ok <- JSON.validate(snapshot.source, [:source]),
         :ok <- JSON.validate(snapshot.metadata, [:metadata]),
         :ok <-
           snapshot_routes(
             snapshot.routes,
             snapshot.application_id,
             snapshot.catalog,
             snapshot.catalog_digest
           ),
         :ok <- matching_route_ids(snapshot.routes),
         :ok <- unique_paths(snapshot.routes),
         :ok <- matching_digest(snapshot) do
      {:ok, snapshot}
    end
  end

  def validate(value), do: invalid(:invalid_snapshot, "Expected a Snapshot", %{value: value})

  @doc "Encodes one verified Snapshot as a portable database document."
  @spec encode(t()) :: {:ok, map()} | {:error, Exception.t()}
  def encode(%__MODULE__{} = snapshot) do
    with {:ok, snapshot} <- validate(snapshot), do: wire_document(snapshot)
  end

  def encode(value), do: invalid(:invalid_snapshot, "Expected a Snapshot", %{value: value})

  @doc "Decodes and verifies one portable Snapshot document."
  @spec decode(map()) :: {:ok, t()} | {:error, Exception.t()}
  def decode(%{"type" => @document_type, "vsn" => @document_vsn} = document) do
    with :ok <- exact_wire_keys(document),
         {:ok, routes} <- decode_routes(document["routes"]),
         {:ok, snapshot} <-
           new(%{
             id: document["id"],
             digest: document["digest"],
             application_id: document["application_id"],
             build_id: document["build_id"],
             catalog: document["catalog"],
             catalog_digest: document["catalog_digest"],
             routes: routes,
             source: document["source"],
             metadata: document["metadata"]
           }) do
      {:ok, snapshot}
    end
  end

  def decode(value) do
    invalid(:invalid_snapshot_document, "Snapshot document is invalid", %{value: value})
  end

  @doc "Opens one route with the exact trusted Catalog."
  @spec open(t() | map(), String.t(), keyword()) ::
          {:ok, map()} | {:error, Exception.t()}
  def open(snapshot, route_id, opts \\ [])

  def open(document, route_id, opts) when is_map(document) and not is_struct(document) do
    with {:ok, snapshot} <- decode(document), do: open(snapshot, route_id, opts)
  end

  def open(%__MODULE__{} = snapshot, route_id, opts)
      when is_binary(route_id) and is_list(opts) do
    if Keyword.keyword?(opts) do
      with {:ok, snapshot} <- validate(snapshot),
           {:ok, catalog} <- required_catalog(opts),
           :ok <- matching_catalog(snapshot, catalog),
           {:ok, route} <- fetch_route(snapshot, route_id),
           {:ok, definition} <- Release.definition(route.release, catalog: catalog) do
        {:ok, %{snapshot: snapshot, route: route, release: route.release, definition: definition}}
      end
    else
      invalid(:invalid_options, "Snapshot options must be a keyword list", %{options: opts})
    end
  end

  def open(value, route_id, opts) do
    invalid(:invalid_snapshot, "Snapshot route cannot be opened", %{
      snapshot: value,
      route: route_id,
      options: opts
    })
  end

  @doc "Returns one route from a verified Snapshot."
  @spec fetch_route(t(), String.t()) :: {:ok, Route.t()} | {:error, Error.t()}
  def fetch_route(%__MODULE__{routes: routes}, id) when is_binary(id) do
    case Map.fetch(routes, id) do
      {:ok, route} -> {:ok, route}
      :error -> invalid(:unknown_snapshot_route, "Snapshot route does not exist", %{route: id})
    end
  end

  defp normalize_routes(routes) when is_list(routes) do
    Enum.reduce_while(routes, {:ok, %{}}, fn value, {:ok, result} ->
      case Route.new(value) do
        {:ok, route} -> put_route(result, route)
        {:error, _error} = error -> {:halt, error}
      end
    end)
  end

  defp normalize_routes(routes) when is_map(routes) and not is_struct(routes) do
    Enum.reduce_while(routes, {:ok, %{}}, fn {id, value}, {:ok, result} ->
      value =
        if is_map(value) and not is_struct(value), do: put_route_id(value, id), else: value

      case Route.new(value) do
        {:ok, route} when route.id == id ->
          put_route(result, route)

        {:ok, route} ->
          {:halt,
           invalid(:snapshot_identity_mismatch, "Snapshot route key does not match its ID", %{
             key: id,
             id: route.id
           })}

        {:error, _error} = error ->
          {:halt, error}
      end
    end)
  end

  defp normalize_routes(value) do
    invalid(:invalid_snapshot, "Snapshot routes must be a map or list", %{routes: value})
  end

  defp put_route(routes, route) do
    if Map.has_key?(routes, route.id) do
      {:halt,
       invalid(:duplicate_snapshot_route, "Snapshot route ID is duplicated", %{id: route.id})}
    else
      {:cont, {:ok, Map.put(routes, route.id, route)}}
    end
  end

  defp put_route_id(value, id) do
    if Map.has_key?(value, :id) or Map.has_key?(value, "id") do
      value
    else
      Map.put(value, :id, id)
    end
  end

  defp snapshot_routes(routes, application_id, catalog_id, catalog_digest)
       when map_size(routes) > 0 do
    Enum.reduce_while(routes, :ok, fn {_id, route}, :ok ->
      release = route.release

      result =
        with {:ok, _release} <- Release.validate(release),
             :ok <- equal(:application_id, application_id, release.application_id),
             :ok <- equal(:catalog, catalog_id, release.catalog),
             :ok <- equal(:catalog_digest, catalog_digest, release.catalog_digest) do
          :ok
        end

      case result do
        :ok -> {:cont, :ok}
        {:error, _error} = error -> {:halt, error}
      end
    end)
  end

  defp snapshot_routes(_routes, _application_id, _catalog_id, _catalog_digest) do
    invalid(:invalid_snapshot, "Snapshot requires at least one route", %{})
  end

  defp matching_route_ids(routes) do
    case Enum.find(routes, fn {id, route} -> id != route.id end) do
      nil ->
        :ok

      {id, route} ->
        invalid(:snapshot_identity_mismatch, "Snapshot route key does not match its ID", %{
          key: id,
          id: route.id
        })
    end
  end

  defp unique_paths(routes) do
    paths = Enum.map(routes, fn {_id, route} -> route.path end)

    if Enum.uniq(paths) == paths do
      :ok
    else
      invalid(:duplicate_snapshot_path, "Snapshot route paths must be unique", %{paths: paths})
    end
  end

  defp equal(_field, value, value), do: :ok

  defp equal(field, expected, actual) do
    invalid(:snapshot_release_mismatch, "Snapshot Release does not match the Snapshot", %{
      field: field,
      expected: expected,
      actual: actual
    })
  end

  defp matching_catalog(snapshot, catalog) do
    with :ok <- equal(:catalog, snapshot.catalog, catalog.id),
         do: equal(:catalog_digest, snapshot.catalog_digest, catalog.digest)
  end

  defp matching_digest(snapshot) do
    with {:ok, artifact} <- artifact(snapshot),
         {:ok, actual} <- JSON.digest(artifact) do
      if actual == snapshot.digest do
        :ok
      else
        invalid(:snapshot_digest_mismatch, "Snapshot content does not match its digest", %{
          expected: snapshot.digest,
          actual: actual
        })
      end
    end
  end

  defp wire_document(snapshot) do
    with {:ok, artifact} <- artifact(snapshot) do
      {:ok,
       Map.merge(artifact, %{
         "type" => @document_type,
         "vsn" => @document_vsn,
         "digest" => snapshot.digest
       })}
    end
  end

  defp artifact(snapshot) do
    with {:ok, content} <- content_artifact(snapshot) do
      {:ok, Map.put(content, "id", snapshot.id)}
    end
  end

  defp content_artifact(snapshot) do
    with {:ok, routes} <- encode_routes(snapshot.routes) do
      {:ok,
       %{
         "application_id" => snapshot.application_id,
         "build_id" => snapshot.build_id,
         "catalog" => snapshot.catalog,
         "catalog_digest" => snapshot.catalog_digest,
         "routes" => routes,
         "source" => snapshot.source,
         "metadata" => snapshot.metadata
       }}
    end
  end

  defp encode_routes(routes) do
    Enum.reduce_while(routes, {:ok, %{}}, fn {id, route}, {:ok, result} ->
      case Release.encode(route.release) do
        {:ok, document} ->
          encoded = %{
            "id" => route.id,
            "path" => route.path,
            "label" => route.label,
            "release" => document
          }

          {:cont, {:ok, Map.put(result, id, encoded)}}

        {:error, _error} = error ->
          {:halt, error}
      end
    end)
  end

  defp decode_routes(routes) when is_map(routes) and not is_struct(routes) do
    Enum.reduce_while(routes, {:ok, %{}}, fn {id, document}, {:ok, result} ->
      value = %{
        id: document["id"],
        path: document["path"],
        label: document["label"],
        release: document["release"]
      }

      case Route.new(value) do
        {:ok, %{id: ^id} = route} ->
          {:cont, {:ok, Map.put(result, id, route)}}

        {:ok, route} ->
          {:halt,
           invalid(:snapshot_identity_mismatch, "Snapshot route key does not match its ID", %{
             key: id,
             id: route.id
           })}

        {:error, _error} = error ->
          {:halt, error}
      end
    end)
  end

  defp decode_routes(value) do
    invalid(:invalid_snapshot_document, "Snapshot routes are invalid", %{routes: value})
  end

  defp digest_artifact({:ok, artifact}), do: JSON.digest(artifact)
  defp digest_artifact({:error, _error} = error), do: error

  defp parse(snapshot) do
    case Zoi.parse(@schema, snapshot) do
      {:ok, snapshot} -> {:ok, snapshot}
      {:error, issues} -> invalid(:invalid_snapshot, "Snapshot is invalid", %{issues: issues})
    end
  end

  defp parse_attrs(attrs) do
    case Zoi.parse(@attrs_schema, attrs) do
      {:ok, parsed} -> {:ok, struct!(__MODULE__, parsed)}
      {:error, issues} -> invalid(:invalid_snapshot, "Snapshot is invalid", %{issues: issues})
    end
  end

  defp required_option(opts, key) do
    case Keyword.get(opts, key) do
      value when is_binary(value) and byte_size(value) > 0 ->
        {:ok, value}

      value ->
        invalid(:invalid_snapshot, "Snapshot option is required", %{option: key, value: value})
    end
  end

  defp required_catalog(opts) do
    case Keyword.fetch(opts, :catalog) do
      {:ok, catalog} -> Catalog.resolve(catalog)
      :error -> invalid(:invalid_snapshot, "Snapshot Catalog is required", %{option: :catalog})
    end
  end

  defp exact_wire_keys(document) do
    if Enum.sort(Map.keys(document)) == Enum.sort(@wire_keys) do
      :ok
    else
      invalid(:invalid_snapshot_document, "Snapshot document fields are invalid", %{
        fields: Map.keys(document)
      })
    end
  end

  defp invalid(code, message, details) do
    {:error, Error.new(code, message, details: details)}
  end
end
