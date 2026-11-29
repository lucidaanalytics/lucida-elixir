# lucida (Elixir)

Server SDK for Lucida. No hex dependencies: OTP `:httpc` for HTTP and the built-in `JSON` module, so it needs
Elixir >= 1.18 (OTP 25+).

## Install

From GitHub, [lucidaanalytics/lucida-elixir](https://github.com/lucidaanalytics/lucida-elixir), release `v0.1.0`:

```elixir
# mix.exs, in deps
{:lucida, github: "lucidaanalytics/lucida-elixir", tag: "v0.1.0"}
```

Then `mix deps.get`. The Hex package `lucida` is coming (`{:lucida, "~> 0.1"}`).


```elixir
children = [{Lucida.Client, name: MyApp.Lucida, api_key: "lc_pk_...", secret_key: "lc_sk_...", host: "https://capture.lucidace.com"}]

Lucida.Client.capture(MyApp.Lucida, "u1", "purchase", %{"total" => 12}, groups: %{"company" => "acme"})
Lucida.Client.identify(MyApp.Lucida, "u1", %{"plan" => "pro"})
Lucida.Client.create_alias(MyApp.Lucida, "u1", "anon-9")
Lucida.Client.group_identify(MyApp.Lucida, "company", "acme", %{"seats" => 5})
Lucida.Client.feature_enabled?(MyApp.Lucida, "new-checkout", "u1", person_properties: %{"plan" => "pro"})
Lucida.Client.shutdown(MyApp.Lucida)
```

- Events queue in a GenServer (bounded by `:max_queue_size`, oldest dropped) and go out as `POST /v1/batch` in
  batches of `:flush_at` (20), on a timer (`:flush_interval_ms`) and on `flush/1`. A failed batch stays queued and
  is retried with exponential backoff; 4xx other than 408/429 drops it. Each event has a uuid v7 (at-least-once,
  deduped server-side). Bodies over 1 KB are gzipped.
- With `:secret_key`, flag definitions load from `/v1/flags/definitions` (ETag aware, re-polled every `:flag_poll_ms`)
  and evaluate locally. `get_feature_flag/4` returns `false`, `true`, a variant key, or `nil` when unknown or the flag
  needs server data (cohorts); it records `$feature_flag_called` and `$exposure` once per user, flag and value.
- `fallbacks: %{"new-checkout" => false}` serves that value (reason `"fallback"`, no exposure) when a flag read fails or the
  flag is unknown; `get_feature_flag_details/4` returns `%{value, payload, variant, reason, condition_index, request_id,
  locally_evaluated}`. The per-call `:default` applies only when the key has no fallback.
- The HTTP port is `Lucida.Http`; pass `http: MyAdapter` to replace the default `Lucida.Http.Httpc`.
- Super properties: `register(lc, %{"app" => "web"})` adds them to every event (the event's own properties win);
  `unregister(lc, "app")` removes one; `super_properties:` sets the first ones at start.
- Historical import: `import_events(lc, [%{distinct_id: "u", event: "order", timestamp: "2024-01-02T03:04:05Z"}])`
  posts to `/v1/s2s/batch` with the secret key, timestamps kept, 1000 per request; `{:ok, sent}` or `{:error, ...}`.
- Definitions cache: `definitions_cache: {MyCache, arg}` (a `Lucida.DefinitionsCache`) is read at start, so flags work
  before the first fetch, and written after every successful poll.
- Tests: start the client with `Lucida.Test.opts()` (`test_mode: true`): nothing is sent, `Lucida.Test.captured_events/1`
  returns every event (exposures too), `Lucida.Test.reset/1` clears them, `Lucida.Test.set_flags/2` loads fixture flags.
- OpenFeature: with `{:open_feature, "~> 0.1"}` in your deps, `OpenFeature.set_provider(%Lucida.OpenFeature{client: lc})`.
  `targeting_key` is the distinct id, `groups` the groups, other context keys person properties; strings read the variant
  key, numbers and maps the payload.

`mix test` runs the unit tests and the shared `testdata/flags` vectors (basic, g10, sticky, generated 10,000) plus
the `testdata/events/server_sdk.json` wire fixtures. Multi-kind contexts (`vectors_g18.json`) are not supported.

---

This repository is a read-only mirror of the Lucida monorepo (synced by a script, never edited by hand); releases and provenance attestations are built here by GitHub Actions. Issues are welcome, changes land upstream.
