defmodule Lucida.OpenFeature.Resolve do
  @moduledoc false
  # Pure mapping from a Lucida flag read to an OpenFeature result, kept apart from the provider so it is testable
  # without the open_feature package.

  @doc "Evaluation context to `{distinct_id, opts}`: `targeting_key` is the distinct id, `groups` the groups, the rest person properties."
  def context(ctx) do
    ctx = Map.new(ctx || %{}, fn {k, v} -> {to_string(k), v} end)
    {id, rest} = Map.pop(ctx, "targeting_key")
    {groups, props} = Map.pop(rest, "groups")
    {id, [groups: groups || %{}, person_properties: props]}
  end

  @doc "`{:ok, %{value, reason, variant, error_code}}` or `{:error, :flag_not_found}` for a details map from `Lucida.Client`."
  def result(nil, _type, _default), do: {:error, :flag_not_found}

  def result(d, type, default) do
    case typed(type, d.value, d.payload) do
      {:ok, v} -> {:ok, %{value: v, reason: reason(d.reason), variant: d.variant, error_code: nil}}
      :mismatch -> {:ok, %{value: default, reason: :error, variant: nil, error_code: :type_mismatch}}
    end
  end

  defp typed(:boolean, v, _), do: {:ok, v != false}
  defp typed(:string, v, _) when is_binary(v), do: {:ok, v}
  defp typed(:string, _, p) when is_binary(p), do: {:ok, p}
  defp typed(:number, _, p) when is_number(p), do: {:ok, p}
  defp typed(:map, _, p) when is_map(p), do: {:ok, p}
  defp typed(_, _, _), do: :mismatch

  @doc "Lucida reason to an OpenFeature reason (testdata/openfeature/reasons.json, without the per-condition split)."
  def reason(r) when r in ["inactive", "kill_switch"], do: :disabled
  def reason(r) when r in ["no_condition_match", "prerequisite_failed", "fallback"], do: :default
  def reason(r) when r in ["sticky_bucket", "out_of_rollout", "holdout", "namespace_excluded"], do: :split
  def reason(r) when r in ["condition_match", "preview", "user_preview"], do: :targeting_match
  def reason(_), do: :unknown
end

if Code.ensure_loaded?(OpenFeature.Provider) do
  defmodule Lucida.OpenFeature do
    @moduledoc """
    OpenFeature provider (compiled only when `:open_feature` is a dependency of your app):

        OpenFeature.set_provider(%Lucida.OpenFeature{client: MyApp.Lucida})
        client = OpenFeature.get_client()
        OpenFeature.Client.get_boolean_value(client, "new-checkout", false, context: %{"targeting_key" => user.id})

    `targeting_key` is the distinct id, `groups` (`%{type => key}`) the groups, any other key a person property.
    Booleans read the flag value; strings the variant key (or a string payload); numbers and maps the payload.
    Exposures are recorded as for `Lucida.Client.get_feature_flag/4`.
    """
    @behaviour OpenFeature.Provider

    alias Lucida.OpenFeature.Resolve
    alias OpenFeature.ResolutionDetails

    defstruct name: "Lucida", client: nil, domain: nil, state: :not_ready, hooks: []

    @impl true
    def initialize(provider, domain, _context), do: {:ok, %{provider | state: :ready, domain: domain}}

    @impl true
    def shutdown(_provider), do: :ok

    @impl true
    def resolve_boolean_value(p, key, default, ctx), do: resolve(p, key, :boolean, default, ctx)
    @impl true
    def resolve_string_value(p, key, default, ctx), do: resolve(p, key, :string, default, ctx)
    @impl true
    def resolve_number_value(p, key, default, ctx), do: resolve(p, key, :number, default, ctx)
    @impl true
    def resolve_map_value(p, key, default, ctx), do: resolve(p, key, :map, default, ctx)

    defp resolve(p, key, type, default, ctx) do
      case Resolve.context(ctx) do
        {nil, _} ->
          {:ok, %ResolutionDetails{value: default, reason: :error, error_code: :targeting_key_missing}}

        {id, opts} ->
          case Resolve.result(Lucida.Client.get_feature_flag_details(p.client, key, id, opts), type, default) do
            {:ok, r} -> {:ok, struct(ResolutionDetails, r)}
            err -> err
          end
      end
    rescue
      e -> {:error, :unexpected_error, e}
    end
  end
end
