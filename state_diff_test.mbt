///|
test "state diff compares all four kinds and exact nested bucket changes" {
  let a = @metricstitch.State::new().apply([
      { series: "counter/~", start: 1L, end: 2L, value: 9007199254740993L, },
    ]).state.apply_doubles([
      { series: "duration", start: 1L, end: 2L, value: 0.5, },
    ]).state.apply_histograms([hist(1L, 2L)]).state.apply_exponentials([
      { ..exp_sample(1L, 2L), series: "exponential", },
    ]).state
  let b = a.apply([{ series: "counter/~", start: 2L, end: 3L, value: 7L, }]).state.apply_doubles([
        { series: "duration", start: 2L, end: 3L, value: 0.25, },
      ],
    ).state.apply_histograms([hist(2L, 3L)]).state.apply_exponentials([
      { ..exp_sample(2L, 3L), series: "exponential", },
    ]).state
  let saved_a = a.checkpoint().stringify()
  let saved_b = b.checkpoint().stringify()
  let diff = a.diff(b)
  assert_eq(diff.unchanged, 0)
  assert_eq(diff.changes.map(c => c.series), [
    "counter/~", "duration", "exponential", "latency",
  ])
  assert_true(diff.changes.iter().all(c => c.kind == @metricstitch.Changed))
  assert_eq(diff.changes[0].paths, [
    "/delta", "/lastEnd", "/lastStart", "/total",
  ])
  assert_true(
    diff.changes[0].before is Some({ "total": String("9007199254740993"), .. }),
  )
  assert_true(
    diff.changes[0].after is Some({ "total": String("9007199254741000"), .. }),
  )
  assert_true(diff.changes[2].paths.contains("/total/positive/bucketCounts/0"))
  assert_true(diff.changes[3].paths.contains("/total/bucketCounts/0"))
  let reverse = b.diff(a)
  for i, c in diff.changes {
    assert_eq(c.before, reverse.changes[i].after)
    assert_eq(c.after, reverse.changes[i].before)
    assert_eq(c.paths, reverse.changes[i].paths)
  }
  assert_eq(a.checkpoint().stringify(), saved_a)
  assert_eq(b.checkpoint().stringify(), saved_b)
}

///|
test "state diff ignores insertion order but exposes capacity additions and removals" {
  let x : @metricstitch.Sample = { series: "a", start: 1L, end: 2L, value: 1L, }
  let y : @metricstitch.Sample = { ..x, series: "z", }
  let a = @metricstitch.State::new().apply([y, x]).state
  let b = @metricstitch.State::new().apply([x, y]).state
  assert_eq(a.diff(b).changes.length(), 0)
  assert_eq(a.diff(b).unchanged, 2)
  let smaller = @metricstitch.State::new(max_series=2).apply([x]).state
  let diff = a.diff(smaller)
  assert_eq(diff.before_capacity, 1024)
  assert_eq(diff.after_capacity, 2)
  assert_eq(diff.unchanged, 1)
  assert_true(diff.changes[0].kind == @metricstitch.Removed)
  assert_eq(diff.changes[0].paths, [""])
  assert_eq(diff.changes[0].after, None)
  let reverse = smaller.diff(a)
  assert_true(reverse.changes[0].kind == @metricstitch.Added)
  assert_eq(reverse.changes[0].before, None)
  assert_eq(reverse.changes[0].after, diff.changes[0].before)
  let changed_kind = @metricstitch.State::new().apply_doubles([
      { series: "a", start: 1L, end: 2L, value: 1.0, },
    ]).state
  assert_true(smaller.diff(changed_kind).changes[0].paths.contains("/kind"))
}

///|
test "state diff normalizes restored checkpoints and detects explicit layout migration" {
  let original = @metricstitch.State::new().apply_histograms([hist(1L, 2L)]).state
  let restored = @metricstitch.State::restore(
    @metricstitch.parse_input(original.checkpoint().stringify()),
  )
  assert_eq(original.diff(restored).changes.length(), 0)
  let coarse = restored.coarsen_histogram("latency", [])
  let diff = restored.diff(coarse)
  assert_eq(diff.changes.length(), 1)
  assert_true(diff.changes[0].paths.contains("/delta/explicitBounds/0"))
  assert_true(diff.changes[0].paths.contains("/total/bucketCounts/1"))
  assert_true(diff.changes[0].kind == @metricstitch.Changed)
  // A changed report intentionally makes no claim about ancestry or safety.
  assert_eq(coarse.diff(restored).changes[0].paths, diff.changes[0].paths)
}

///|
test "state diff budgets fail atomically and results own every nested array" {
  let empty = @metricstitch.State::new()
  let state = empty.apply_histograms([hist(1L, 2L)]).state
  let saved = state.checkpoint().stringify()
  let diff = empty.diff(state, max_changes=1, max_paths=1)
  let report = diff.to_json()
  guard report
    is {
      "changes": [
        { "after": { "total": { "bucketCounts": Array(counts), .. }, .. }, .. },
      ],
      ..
    } else {
    fail("report")
  }
  counts[0] = Json("999")
  assert_eq(state.checkpoint().stringify(), saved)
  assert_true(diff.to_json() != report)
  for (changes, paths) in [(0, 1), (1, 0), (100001, 1), (1, 100001)] {
    assert_true(
      (Some(empty.diff(state, max_changes=changes, max_paths=paths)) catch {
        _ => None
      })
      is None,
    )
  }
  let next = state.apply_histograms([hist(2L, 3L)]).state
  assert_true((Some(state.diff(next, max_paths=1)) catch { _ => None }) is None)
  let two = state.apply([{ series: "other", start: 1L, end: 2L, value: 1L, }]).state
  assert_true(
    (Some(empty.diff(two, max_changes=1)) catch { _ => None }) is None,
  )
  assert_eq(state.checkpoint().stringify(), saved)
  assert_eq(empty.diff(state).changes.length(), 1)
}
