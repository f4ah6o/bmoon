import test from "node:test";
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { evaluateDriftVerdict } from "./check_blood_browser_drift.mjs";

test("transpile pass without heme JS engine verification never auto-approves pin promotion", () => {
  const verdict = evaluateDriftVerdict({
    auditOk: true,
    warnOk: true,
    isExternallyBlocked: false,
  });
  assert.equal(verdict.transpile_compat_eligible, true);
  assert.equal(verdict.js_engine_compat_eligible, false);
  assert.equal(verdict.js_engine_compat_status, "UNVERIFIED_MOVED_TO_HEME");
  assert.equal(
    verdict.js_engine_compat_authority,
    "f4ah6o/heme/.github/workflows/test262.yml",
  );
  assert.equal(verdict.pin_promotion_eligible, false);
  assert.equal(verdict.status, "TRANSPILER_PASS_ENGINE_UNVERIFIED");
});

test("pin promotion requires both transpile and JS engine compatibility", () => {
  const verdict = evaluateDriftVerdict({
    auditOk: true,
    warnOk: true,
    isExternallyBlocked: false,
    jsEngineCompatVerified: true,
  });
  assert.equal(verdict.transpile_compat_eligible, true);
  assert.equal(verdict.js_engine_compat_eligible, true);
  assert.equal(verdict.js_engine_compat_status, "VERIFIED");
  assert.equal(verdict.pin_promotion_eligible, true);
  assert.equal(verdict.status, "PASS");
});

test("external blocker yields BLOCKED with both compat flags false", () => {
  const verdict = evaluateDriftVerdict({
    auditOk: false,
    warnOk: false,
    isExternallyBlocked: true,
  });
  assert.equal(verdict.transpile_compat_eligible, false);
  assert.equal(verdict.js_engine_compat_eligible, false);
  assert.equal(verdict.pin_promotion_eligible, false);
  assert.equal(verdict.status, "BLOCKED");
});

test("warning ratchet or audit failure yields FAIL even if JS engine compat is verified", () => {
  const warnFail = evaluateDriftVerdict({
    auditOk: true,
    warnOk: false,
    isExternallyBlocked: false,
    jsEngineCompatVerified: true,
  });
  assert.equal(warnFail.transpile_compat_eligible, false);
  assert.equal(warnFail.pin_promotion_eligible, false);
  assert.equal(warnFail.status, "FAIL");

  const auditFail = evaluateDriftVerdict({
    auditOk: false,
    warnOk: true,
    isExternallyBlocked: false,
    jsEngineCompatVerified: true,
  });
  assert.equal(auditFail.transpile_compat_eligible, false);
  assert.equal(auditFail.pin_promotion_eligible, false);
  assert.equal(auditFail.status, "FAIL");
});

test("CLI rejects removed --test262-dir option", () => {
  const res = spawnSync(
    process.execPath,
    ["scripts/check_blood_browser_drift.mjs", "--test262-dir", "/tmp/test262"],
    { encoding: "utf8" },
  );
  assert.equal(res.status, 64);
  assert.match(res.stderr, /Unknown argument: --test262-dir/);
});
