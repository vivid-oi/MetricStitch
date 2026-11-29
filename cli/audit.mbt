///|
// At most one bounded record/chunk queue per file; no whole-recording load.
priv struct AuditReader {
  file : @fs.File
  label : String
  mut decoder : @metricstitch.NdjsonDecoder
  mut lines : Array[String]
  mut cursor : Int32
  mut eof : Bool
}

///|
async fn AuditReader::next(self : AuditReader) -> String? {
  for ;; {
    if self.cursor < self.lines.length() {
      let line = self.lines[self.cursor]
      self.cursor += 1
      return Some(line)
    }
    if self.eof {
      return None
    }
    if self.file.read_some(max_len=65536) is Some(bytes) {
      let framed = self.decoder.feed(bytes) catch {
        @metricstitch.Invalid(message) => fail(self.label + ": " + message)
      }
      self.decoder = framed.decoder
      self.lines = framed.lines
      self.cursor = 0
    } else {
      self.eof = true
      return self.decoder.finish() catch {
        @metricstitch.Invalid(message) => fail(self.label + ": " + message)
      }
    }
  }
}

///|
fn audit_reader(file : @fs.File, label : String) -> AuditReader raise {
  if file.kind() != Regular {
    fail("audit inputs must be regular UTF-8 files")
  }
  {
    file,
    label,
    decoder: @metricstitch.NdjsonDecoder::new(),
    lines: [],
    cursor: 0,
    eof: false,
  }
}

///|
async fn audit_stream(
  source_path : String,
  receipt_path : String,
  initial : @metricstitch.ReplaySession,
) -> Unit {
  let source_file = @fs.open(source_path[:], mode=ReadOnly)
  defer source_file.close()
  let receipt_file = @fs.open(receipt_path[:], mode=ReadOnly)
  defer receipt_file.close()
  let source = audit_reader(source_file, "source NDJSON")
  let receipts = audit_reader(receipt_file, "receipt NDJSON")
  let mut current = initial
  let mut duplicates = 0L
  let mut verified = 0L
  while source.next() is Some(line) {
    guard receipts.next() is Some(receipt_line) else {
      fail(
        "receipt stream ended before the source; after verified ordinal " +
        current.record_count().to_string(),
      )
    }
    let receipt = @metricstitch.parse_input(receipt_line) catch {
      @metricstitch.Invalid(message) =>
        fail(
          "invalid receipt JSON after verified ordinal " +
          current.record_count().to_string() +
          ": " +
          message,
        )
    }
    current = current.verify_record(line, receipt)
    // verify_record already checked the exact duplicate count and Int32 range.
    guard receipt is { "duplicates": Number(n, ..), .. } else {
      abort("verified receipt")
    }
    let count = n.to_int64()
    if count > 9223372036854775807L - duplicates {
      fail("audit duplicate total overflow")
    }
    duplicates += count
    verified += 1L // bounded by the validated ReplaySession ordinal
  }
  if receipts.next() is Some(_) {
    fail("receipt stream contains records beyond the source")
  }
  let report : Json = {
    "verified": Json(verified.to_string()),
    "previousOrdinal": Json(initial.record_count().to_string()),
    "lastOrdinal": Json(current.record_count().to_string()),
    "duplicates": Json(duplicates.to_string()),
    "state": current.state().summary(),
  }
  @stdio.stdout.write(report.stringify() + "\n")
}
