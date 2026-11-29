defmodule Lucida.ParityTest do
  use ExUnit.Case, async: false

  alias Lucida.{Client, FakeHttp}
  alias Lucida.OpenFeature.Resolve

  @flag %{"key" => "on", "type" => "boolean", "active" => true, "salt" => "s", "aggregation" => %{"kind" => "person"}, "conditions" => [%{"rollout_pct" => 100}]}

  setup do
    start_supervised!(%{id: FakeHttp, start: {FakeHttp, :start_link, []}})
    :ok
  end

  defp client(extra \\ []) do
    start_supervised!({Client, [api_key: "lc_pk_x", http: FakeHttp, flush_interval_ms: 3_600_000] ++ extra})
  end

  test "super properties ride on every event; the event's own properties win; unregister removes one" do
    lc = client(super_properties: %{"tier" => "free"})
    Client.register(lc, %{"app" => "web", "tier" => "pro"})
    Client.capture(lc, "u", "a", %{"tier" => "trial"})
    Client.unregister(lc, "app")
    Client.capture(lc, "u", "b")
    Client.flush(lc)
    [a, b] = FakeHttp.events()
    assert a["properties"]["tier"] == "trial"
    assert a["properties"]["app"] == "web"
    assert b["properties"]["tier"] == "pro"
    refute Map.has_key?(b["properties"], "app")
  end

  test "test mode keeps events in memory, sends nothing, and set_definitions provides fixture flags" do
    lc = client(Lucida.Test.opts(http: FakeHttp, secret_key: "lc_sk_x"))
    Lucida.Test.set_flags(lc, [@flag])
    Client.capture(lc, "u", "signed_up")
    assert Client.get_feature_flag(lc, "on", "u") == true
    assert ["signed_up", "$feature_flag_called", "$exposure"] == Enum.map(Lucida.Test.captured_events(lc), & &1["event"])
    assert Client.flush(lc) == :ok
    assert FakeHttp.requests() == []
    Lucida.Test.reset(lc)
    assert Lucida.Test.captured_events(lc) == []
  end

  defmodule Cache do
    @behaviour Lucida.DefinitionsCache
    def get(pid), do: Agent.get(pid, & &1)
    def put(pid, flags), do: Agent.update(pid, fn _ -> flags end)
  end

  test "definitions cache serves flags before the first fetch and is written after a poll" do
    {:ok, store} = Agent.start_link(fn -> [@flag] end)
    FakeHttp.respond([FakeHttp.status(500)])
    lc = client(secret_key: "lc_sk_x", definitions_cache: {Cache, store})
    assert Client.get_feature_flag(lc, "on", "u", send_exposure: false) == true
    newer = %{@flag | "key" => "newer"}
    FakeHttp.respond([{:ok, %{status: 200, body: JSON.encode!(%{"flags" => [newer]}), headers: []}}])
    assert Client.reload_feature_flags(lc)
    assert Agent.get(store, & &1) == [newer]
  end

  test "import_events posts to /v1/s2s/batch with the secret key and keeps timestamps" do
    # The first response answers the definitions fetch the client makes at start, the second the import.
    FakeHttp.respond([FakeHttp.status(500), FakeHttp.status(200)])
    lc = client(secret_key: "lc_sk_x")
    Client.register(lc, %{"source" => "import"})
    events = [%{distinct_id: "u", event: "old", timestamp: "2024-01-02T03:04:05.000Z", properties: %{"n" => 1}}]
    assert {:ok, 1} = Client.import_events(lc, events)
    req = Enum.find(FakeHttp.requests(), &String.ends_with?(&1.url, "/v1/s2s/batch"))
    assert {"authorization", "Bearer lc_sk_x"} in req.headers
    [e] = JSON.decode!(req.body)["batch"]
    assert e["timestamp"] == "2024-01-02T03:04:05.000Z"
    assert e["properties"]["n"] == 1 and e["properties"]["source"] == "import"
    FakeHttp.respond([FakeHttp.status(400)])
    assert {:error, {:status, 400, 0}} = Client.import_events(lc, events)
    assert_raise ArgumentError, fn -> Client.import_events(client(api_key: "k2", name: :no_secret), events) end
  end

  test "OpenFeature mapping: context, typed values, reasons" do
    assert {"u1", [groups: %{"company" => "acme"}, person_properties: %{"plan" => "pro"}]} ==
             Resolve.context(%{"targeting_key" => "u1", "groups" => %{"company" => "acme"}, "plan" => "pro"})

    d = %{value: "blue", payload: %{"a" => 1}, variant: "blue", reason: "condition_match"}
    assert {:ok, %{value: true, reason: :targeting_match, variant: "blue"}} = Resolve.result(d, :boolean, false)
    assert {:ok, %{value: "blue"}} = Resolve.result(d, :string, "x")
    assert {:ok, %{value: %{"a" => 1}}} = Resolve.result(d, :map, %{})
    assert {:ok, %{value: 7, error_code: :type_mismatch}} = Resolve.result(d, :number, 7)
    assert {:error, :flag_not_found} = Resolve.result(nil, :boolean, false)
    assert Resolve.reason("kill_switch") == :disabled and Resolve.reason("out_of_rollout") == :split
  end
end
