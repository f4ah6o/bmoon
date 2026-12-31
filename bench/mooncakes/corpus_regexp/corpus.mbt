///|
/// Realistic regex search & capture corpus: 6 patterns x 4 inputs = 24 cases (12 matches, 12 non-matches).
pub fn regexp_patterns() -> Array[(String, String)] {
  [
    ("email", "([a-zA-Z0-9._%+-]+)@([a-zA-Z0-9.-]+)\\.([a-zA-Z]{2,})"),
    ("iso_datetime", "([0-9]{4})-([0-9]{2})-([0-9]{2})T([0-9]{2}):([0-9]{2}):([0-9]{2})"),
    ("http_log", "(GET|POST|PUT|DELETE) (/[^ ]+) HTTP/1\\.[01] ([0-9]{3})"),
    ("semver", "v([0-9]+)\\.([0-9]+)\\.([0-9]+)(-[a-z0-9.]+)?"),
    ("kv_config", "([a-z_][a-z0-9_]*)=([a-zA-Z0-9_./:-]+)"),
    ("hex_color", "#([0-9a-fA-F]{6}|[0-9a-fA-F]{3})"),
  ]
}

///|
pub fn regexp_inputs() -> Array[(String, Int, String)] {
  [
    ("email_hit_1", 0, "Contact support team at ops.team+alerts@sub.example.org for incident response."),
    ("email_hit_2", 0, "From: alice_dev99@moonbit.io; To: bob@kernel.org"),
    ("email_miss_1", 0, "No valid address here: user@localhost or @missing.com"),
    ("email_miss_2", 0, "Plain log message without any at-sign separator in text."),
    ("iso_hit_1", 1, "Deployed release at 2026-12-31T14:25:09Z on ubuntu-latest runner."),
    ("iso_hit_2", 1, "[2025-07-04T00:00:00] startup complete"),
    ("iso_miss_1", 1, "Date format 2026/12/31 14:25:09 is not ISO-8601 with T separator."),
    ("iso_miss_2", 1, "Short date 2026-12-31 without time component."),
    ("http_hit_1", 2, "10.0.0.1 - \"GET /api/v2/bench/latest.json HTTP/1.1 200\" 4812"),
    ("http_hit_2", 2, "edge-02 POST /hooks/github HTTP/1.0 202 accepted"),
    ("http_miss_1", 2, "PATCH /api/v2/items HTTP/1.1 200 not in verb set"),
    ("http_miss_2", 2, "GET /api/v2/items HTTP/2 200 wrong protocol version"),
    ("semver_hit_1", 3, "Upgraded compiler to v1.0.0-rc3.20261222 successfully."),
    ("semver_hit_2", 3, "Release tag v0.3.7 published to registry."),
    ("semver_miss_1", 3, "Version 1.2.3 missing leading v prefix."),
    ("semver_miss_2", 3, "Tag v1.2 missing patch number."),
    ("kv_hit_1", 4, "   max_workers=16 timeout_ms=30000"),
    ("kv_hit_2", 4, "endpoint_url=https://f4ah6o.github.io/bmoon/"),
    ("kv_miss_1", 4, "123456=789"),
    ("kv_miss_2", 4, "just plain words without equals sign"),
    ("hex_hit_1", 5, "background-color: #1e293b; border: 1px solid #fff;"),
    ("hex_hit_2", 5, "accent token #0f766e applied to dot plot"),
    ("hex_miss_1", 5, "issue reference #12 or #58 is too short"),
    ("hex_miss_2", 5, "no hash color token in this stylesheet rule"),
  ]
}
