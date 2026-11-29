///|
fn audit_input(start : String, end : String) -> Json {
  let input = compact_fixture()
  guard input
    is {
      "resourceMetrics": [
        { "scopeMetrics": [{ "metrics": Array(metrics), .. }], .. },
      ],
      ..
    } else {
    abort("fixture")
  }
  for metric in metrics {
    guard metric is Object(m) else { abort("metric") }
    for kind in ["sum", "histogram", "exponentialHistogram", "gauge"] {
      if m.get(kind) is Some(Object(body)) &&
        body.get("dataPoints") is Some(Array(points)) {
        if kind != "gauge" {
          body["aggregationTemporality"] = Json(1)
        }
        for point in points {
          guard point is Object(p) else { abort("point") }
          p["startTimeUnixNano"] = Json(start)
          p["timeUnixNano"] = Json(end)
        }
      }
    }
  }
  input
}

///|
test "audit recomputes all kinds retries metadata and restored continuation" {
  let initial = @metricstitch.ReplaySession::new(@metricstitch.State::new())
  let first = audit_input("1", "2").stringify()
  let second = audit_input("2", "3").stringify()
  let one = initial.apply_line(first)
  let verified = initial.verify_record(first, one.receipt())
  assert_eq(verified.checkpoint(), one.session.checkpoint())
  let restored = @metricstitch.ReplaySession::restore(
    @metricstitch.parse_input(verified.checkpoint().stringify()),
  )
  let retry = one.session.apply_line(first)
  assert_eq(retry.duplicates, 4) // Gauge passes through, never suppressed
  let retried = restored.verify_record(first, retry.receipt())
  let next = retry.session.apply_line(second)
  let done = retried.verify_record(second, next.receipt())
  assert_eq(done.checkpoint(), next.session.checkpoint())
  assert_eq(done.record_count(), 3L)
  assert_eq(initial.record_count(), 0L)
  assert_true(next.request.stringify().contains("18014398509481986"))
}

///|
test "audit identifies ordinal duplicate output and checkpoint mismatches atomically" {
  let initial = @metricstitch.ReplaySession::new(@metricstitch.State::new())
  let line = request("1", "2", "5").stringify()
  let record = initial.apply_line(line)
  let saved = initial.checkpoint().stringify()
  for
    (field, value, diagnostic) in [
      ("duplicates", Json(1), "/duplicates"),
      ("request", ({ "resourceMetrics": [] } : Json), "/request"),
      (
        "session",
        @metricstitch.ReplaySession::new(@metricstitch.State::new()).apply_line(
          "{\"resourceMetrics\":[]}",
        ).session.checkpoint(),
        "/session/state",
      ),
    ] {
    guard record.receipt() is Object(raw) else { fail("receipt") }
    raw[field] = value
    let result = Some(initial.verify_record(line, Json::object(raw))) catch {
      @metricstitch.Invalid(message) => {
        assert_true(message.contains("/records/1" + diagnostic))
        None
      }
    }
    assert_true(result is None)
    assert_eq(initial.checkpoint().stringify(), saved)
  }
  let later = record.session.apply_line("{\"resourceMetrics\":[]}")
  let ordinal = Some(initial.verify_record(line, later.receipt())) catch {
    @metricstitch.Invalid(message) => {
      assert_true(message.contains("/ordinal"))
      None
    }
  }
  assert_true(ordinal is None)
  assert_true(
    (Some(initial.verify_record("{}", record.receipt())) catch { _ => None })
    is None,
  )
  assert_true(
    (Some(initial.verify_record(line, Json(null))) catch { _ => None }) is None,
  )
  assert_eq(
    initial.verify_record(line, record.receipt()).checkpoint(),
    record.session.checkpoint(),
  )
}

///|
test "audit checks untouched streams capacity and original metadata representation" {
  let seed = @metricstitch.State::new().apply([
      { series: "other", start: 1L, end: 2L, value: 9L, },
    ]).state
  let initial = @metricstitch.ReplaySession::new(seed)
  let line = request("1", "2", "5").stringify()
  let record = initial.apply_line(line)
  let foreign = @metricstitch.ReplaySession::new(@metricstitch.State::new()).apply_line(
    line,
  )
  guard record.receipt() is Object(raw) else { fail("receipt") }
  raw["session"] = foreign.session.checkpoint()
  assert_true(
    (Some(initial.verify_record(line, Json::object(raw))) catch { _ => None })
    is None,
  )
  let capacity = @metricstitch.ReplaySession::new(
    @metricstitch.State::new(max_series=8),
  ).apply_line(line)
  let empty = @metricstitch.ReplaySession::new(@metricstitch.State::new())
  assert_true(
    (Some(empty.verify_record(line, capacity.receipt())) catch { _ => None })
    is None,
  )
  guard record.receipt() is Object(annotated) &&
    annotated.get("request")
    is Some(
      {
        "resourceMetrics": [
          { "scopeMetrics": [{ "metrics": [Object(metric)], .. }], .. },
        ],
        ..
      }
    ) else {
    fail("metric")
  }
  metric["description"] = Json("changed header")
  assert_true(
    (Some(initial.verify_record(line, Json::object(annotated))) catch {
      _ => None
    })
    is None,
  )
  assert_eq(
    initial.verify_record(line, record.receipt()).checkpoint(),
    record.session.checkpoint(),
  )
}

///|
test "audit permits JSON object reordering but owns verified state and refuses ordinal overflow" {
  let initial = @metricstitch.ReplaySession::new(@metricstitch.State::new())
  let line = histogram_request("1", "2").stringify()
  let record = initial.apply_line(line)
  let raw = @metricstitch.parse_input(
    "{\"request\":" +
    record.request.stringify() +
    ",\"ordinal\":\"1\",\"duplicates\":0,\"session\":" +
    record.session.checkpoint().stringify() +
    "}",
  )
  let verified = initial.verify_record(line, raw)
  guard raw
    is {
      "request": {
        "resourceMetrics": [
          {
            "scopeMetrics": [
              {
                "metrics": [
                  { "histogram": { "dataPoints": [Object(point)], .. }, .. },
                ],
                ..
              },
            ],
            ..
          },
        ],
        ..
      },
      ..
    } else {
    fail("histogram")
  }
  point["count"] = Json("999")
  assert_eq(verified.checkpoint(), record.session.checkpoint())
  guard verified.checkpoint() is Object(maximum) else { fail("checkpoint") }
  maximum["records"] = Json("9223372036854775807")
  let end = @metricstitch.ReplaySession::restore(Json::object(maximum))
  assert_true(
    (Some(end.verify_record(line, record.receipt())) catch { _ => None })
    is None,
  )
  assert_eq(end.record_count(), 9223372036854775807L)
}
