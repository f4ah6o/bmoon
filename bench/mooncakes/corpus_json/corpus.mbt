///|
/// Realistic RFC 8259 JSON syntax validation corpus (12 valid, 4 invalid).
pub fn json_cases() -> Array[(String, String)] {
  [
    ("api_user_profile", "{\"id\":48291,\"username\":\"alice_dev\",\"active\":true,\"roles\":[\"admin\",\"maintainer\"],\"profile\":{\"email\":\"alice@example.org\",\"bio\":\"Systems & compiler engineer\\nTokyo, JP\",\"score\":98.75,\"verified\":true},\"tags\":[\"moonbit\",\"wasm\",\"native\",\"bench\"]}"),
    ("nested_config", "{\"server\":{\"host\":\"0.0.0.0\",\"port\":8443,\"tls\":{\"enabled\":true,\"min_version\":\"1.3\",\"ciphers\":[\"TLS_AES_256_GCM_SHA384\",\"TLS_CHACHA20_POLY1305_SHA256\"]}},\"limits\":{\"max_conn\":4096,\"timeout_ms\":15000,\"retry_backoff\":1.5}}"),
    ("metrics_batch", "{\"series\":\"cpu_util\",\"unit\":\"pct\",\"samples\":[{\"ts\":1735600000,\"v\":12.5},{\"ts\":1735600060,\"v\":14.25},{\"ts\":1735600120,\"v\":18.75},{\"ts\":1735600180,\"v\":11.0},{\"ts\":1735600240,\"v\":9.125},{\"ts\":1735600300,\"v\":22.5}],\"meta\":{\"host\":\"runner-01\",\"region\":\"us-east\"}}"),
    ("escaped_strings", "{\"quote\":\"He said \\\"hello\\\"\",\"slash\":\"a\\\\b\\/c\",\"ctrl\":\"line1\\nline2\\tindented\\r\\n\",\"unicode\":\"\\u0041\\u00DF\\u6771\\u4EAC\",\"empty\":\"\"}"),
    ("numeric_edge_valid", "{\"zero\":0,\"neg_zero\":-0,\"int\":-2147483648,\"big\":9007199254740991,\"frac\":0.000123456,\"exp_pos\":6.022e+23,\"exp_neg\":1.602176634e-19,\"arr\":[0,1,-1,2.5,-3.25e2]}"),
    ("deep_array_tree", "[[[[[[1,2,3],[4,5,6]],[[7,8,9],[10,11,12]]],[[[13,14],[15,16]],[[17,18],[19,20]]]]]]"),
    ("package_manifest", "{\"name\":\"demo-pkg\",\"version\":\"1.4.2-rc.1\",\"private\":false,\"dependencies\":{\"core\":\"0.2.0\",\"http\":\"1.1.0\",\"json\":\"0.9.4\",\"crypto\":\"2.0.1\"},\"scripts\":{\"build\":\"moon build --release\",\"test\":\"moon test\"},\"engines\":{\"node\":\">=22\"}}"),
    ("geo_feature", "{\"type\":\"Feature\",\"geometry\":{\"type\":\"Polygon\",\"coordinates\":[[[139.6917,35.6895],[139.7000,35.6895],[139.7000,35.6950],[139.6917,35.6950],[139.6917,35.6895]]]},\"properties\":{\"name\":\"Tokyo\",\"population\":14000000,\"capital\":true,\"notes\":null}}"),
    ("empty_containers", "{\"obj\":{},\"arr\":[],\"nested\":{\"a\":[{},[],{\"b\":null,\"c\":false,\"d\":true}]}}"),
    ("whitespace_heavy", "  \n\t { \r\n \"a\" : [ 1 , 2 , 3 , { \"k\" : \"v\" } ] , \"b\" : true , \"c\" : null } \n "),
    ("event_log_array", "[{\"lvl\":\"INFO\",\"msg\":\"boot\",\"ms\":12},{\"lvl\":\"WARN\",\"msg\":\"cache miss\",\"ms\":45},{\"lvl\":\"ERROR\",\"msg\":\"timeout\",\"ms\":1500,\"retry\":true},{\"lvl\":\"INFO\",\"msg\":\"recovered\",\"ms\":210}]"),
    ("scalar_primitives", "[null,true,false,0,-1,\"hello\",{},[]]"),
    ("invalid_trailing_comma", "{\"a\":1,\"b\":2,}"),
    ("invalid_unquoted_key", "{key:\"value\", \"ok\": true}"),
    ("invalid_unclosed_string", "{\"msg\":\"hello world}"),
    ("invalid_leading_zero", "{\"port\":08080,\"ok\":true}"),
  ]
}
