///|
/// Realistic ISO-8601 UTC date-time corpus (10 valid, 8 invalid).
/// Valid inputs mostly use millisecond precision; zero_millis omits the fraction
/// and both sides normalize it to the canonical JS ISO string
/// (YYYY-MM-DDTHH:MM:SS.sssZ).
pub fn date_cases() -> Array[(String, String)] {
  [
    ("epoch_utc", "1970-01-01T00:00:00.001"),
    ("unix_2024", "2024-01-01T00:00:00.250"),
    ("leap_day", "2024-02-29T12:34:56.789"),
    ("century_leap", "2000-02-29T00:00:00.123"),
    ("non_leap_century", "2100-03-01T01:02:03.004"),
    ("year_end", "1999-12-31T23:59:59.999"),
    ("y2k", "2000-01-01T00:00:00.001"),
    ("pre_epoch", "1969-12-31T23:59:59.999"),
    ("far_future", "2099-12-31T23:59:59.123"),
    ("zero_millis", "2026-06-15T08:30:00"),
    ("invalid_month", "2024-13-01T00:00:00.001"),
    ("invalid_day", "2024-01-00T00:00:00.001"),
    ("invalid_hour", "2024-01-01T25:00:00.001"),
    ("invalid_minute", "2024-01-01T00:60:00.001"),
    ("invalid_second", "2024-01-01T00:00:60.001"),
    ("invalid_separator", "2024/01/01T00:00:00.001"),
    ("invalid_empty_time", "2024-01-01T"),
    ("invalid_text", "not-a-date"),
  ]
}
