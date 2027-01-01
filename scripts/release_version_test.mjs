import test from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";

import { bump, bumpSemver, verify } from "./release_version.mjs";

function makeFixture() {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), "bmoon-release-"));
  fs.mkdirSync(path.join(root, "packages/bmoon_js"), { recursive: true });
  fs.mkdirSync(path.join(root, "pipeline"), { recursive: true });
  fs.writeFileSync(path.join(root, "moon.mod"), [
    "name = \"f4ah6o/bmoon\"",
    "",
    "version = \"0.1.0\"",
    "",
  ].join("\n"));
  fs.writeFileSync(path.join(root, "packages/bmoon_js/moon.mod"), [
    "name = \"f4ah6o/bmoon_js\"",
    "",
    "version = \"0.1.0\"",
    "",
    "import {",
    "  \"f4ah6o/bmoon@0.1.0\",",
    "}",
    "",
  ].join("\n"));
  fs.writeFileSync(path.join(root, "pipeline/pipeline.mbt"), [
    "  buf.write_string(\"\\\"\\n\\nversion = \\\"0.1.0\\\"\\n\")",
    "      buf.write_string(\"@0.1.0\\\",\\n}\\n\")",
    "",
  ].join("\n"));
  fs.writeFileSync(path.join(root, "README.md"), "import { \"f4ah6o/bmoon@0.1.0\", }\n");
  return root;
}

test("bumpSemver handles patch, minor, and major", () => {
  assert.equal(bumpSemver("0.1.0", "patch"), "0.1.1");
  assert.equal(bumpSemver("0.1.9", "minor"), "0.2.0");
  assert.equal(bumpSemver("1.2.3", "major"), "2.0.0");
  assert.throws(() => bumpSemver("0.1.0", "none"));
});

test("bump synchronizes root version, dependency pins, and README only", () => {
  const root = makeFixture();
  try {
    assert.equal(verify(root), "0.1.0");
    assert.equal(bump(root, "patch"), "0.1.1");
    assert.equal(verify(root), "0.1.1");
    const rootMod = fs.readFileSync(path.join(root, "moon.mod"), "utf8");
    assert.match(rootMod, /version = "0\.1\.1"/);
    const jsMod = fs.readFileSync(path.join(root, "packages/bmoon_js/moon.mod"), "utf8");
    assert.match(jsMod, /version = "0\.1\.0"/);
    assert.match(jsMod, /f4ah6o\/bmoon@0\.1\.1/);
    const pipeline = fs.readFileSync(path.join(root, "pipeline/pipeline.mbt"), "utf8");
    assert.match(pipeline, /version = \\"0\.1\.0\\"/);
    assert.match(pipeline, /@0\.1\.1/);
    const readme = fs.readFileSync(path.join(root, "README.md"), "utf8");
    assert.match(readme, /f4ah6o\/bmoon@0\.1\.1/);
  } finally {
    fs.rmSync(root, { recursive: true, force: true });
  }
});

test("verify rejects a mismatched dependency pin without rewriting files", () => {
  const root = makeFixture();
  try {
    const jsModPath = path.join(root, "packages/bmoon_js/moon.mod");
    fs.writeFileSync(jsModPath, fs.readFileSync(jsModPath, "utf8").replace("@0.1.0", "@9.9.9"));
    const before = fs.readFileSync(path.join(root, "moon.mod"), "utf8");
    assert.throws(() => verify(root), /expected 0\.1\.0/);
    assert.throws(() => bump(root, "patch"), /expected 0\.1\.0/);
    assert.equal(fs.readFileSync(path.join(root, "moon.mod"), "utf8"), before);
  } finally {
    fs.rmSync(root, { recursive: true, force: true });
  }
});

