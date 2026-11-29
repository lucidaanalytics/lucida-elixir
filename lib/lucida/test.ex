defmodule Lucida.Test do
  @moduledoc """
  Test helpers. A client started with `test_mode: true` sends nothing: every event it would send (exposures included)
  is kept in memory, in order.

      lc = start_supervised!({Lucida.Client, Lucida.Test.opts()})
      Lucida.Test.set_flags(lc, [my_flag_definition])
      MyApp.signup(lc, "user-1")
      assert [%{"event" => "signed_up"}] = Lucida.Test.captured_events(lc)
      Lucida.Test.reset(lc)
  """

  alias Lucida.Client

  @doc "Client options for test mode; `extra` overrides them."
  def opts(extra \\ []), do: Keyword.merge([api_key: "lc_test", test_mode: true, flush_interval_ms: 3_600_000], extra)

  @doc "Every event captured so far, oldest first."
  def captured_events(server), do: GenServer.call(server, :captured)

  @doc "Forgets the captured events (and anything still queued)."
  def reset(server), do: GenServer.call(server, :reset_captured)

  @doc "Replaces the flag definitions (fixture flags)."
  def set_flags(server, flags), do: Client.set_definitions(server, flags)
end
