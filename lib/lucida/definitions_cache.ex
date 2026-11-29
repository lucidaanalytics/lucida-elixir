defmodule Lucida.DefinitionsCache do
  @moduledoc """
  Where flag definitions are kept between restarts (or shared between nodes): pass `definitions_cache: MyCache` or
  `{MyCache, arg}` to `Lucida.Client.start_link/1`. The client reads it once at start, so flags evaluate before the first
  fetch, and writes it after each successful poll. A cache that raises is ignored (the client keeps polling).

      defmodule MyApp.FlagCache do
        @behaviour Lucida.DefinitionsCache
        def get(_arg), do: :persistent_term.get({__MODULE__, :flags}, nil)
        def put(_arg, flags), do: :persistent_term.put({__MODULE__, :flags}, flags)
      end
  """

  @doc "The cached definitions (the `flags` list of `/v1/flags/definitions`), or `nil`."
  @callback get(arg :: term) :: [map] | nil

  @doc "Stores definitions after a successful poll."
  @callback put(arg :: term, flags :: [map]) :: :ok | term

  require Logger

  @doc false
  def get(nil), do: nil
  def get(mod) when is_atom(mod), do: get({mod, nil})

  def get({mod, arg}) do
    case mod.get(arg) do
      flags when is_list(flags) -> flags
      _ -> nil
    end
  rescue
    e ->
      Logger.warning("lucida: definitions cache get failed: #{Exception.message(e)}")
      nil
  end

  @doc false
  def put(nil, _flags), do: :ok
  def put(mod, flags) when is_atom(mod), do: put({mod, nil}, flags)

  def put({mod, arg}, flags) do
    mod.put(arg, flags)
    :ok
  rescue
    e ->
      Logger.warning("lucida: definitions cache put failed: #{Exception.message(e)}")
      :ok
  end
end
