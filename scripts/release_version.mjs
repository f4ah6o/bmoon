#!/usr/bin/env node

import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const SCRIPT_PATH = fileURLToPath(import.meta.url);
const DEFAULT_ROOT = path.resolve(path.dirname(SCRIPT_PATH), "..");
const VERSION_RE = /^(\d+)\.(\d+)\.(\d+)$/;
const BUMP_KINDS = new Set(["patch", "minor", "major"]);

function readText(rootDir, relPath) {
  return fs.readFileSync(path.join(rootDir, relPath), "utf8");
}

function writeText(rootDir, relPath, content) {
  fs.writeFileSync(path.join(rootDir, relPath), content);
}

function countMatches(text, pattern) {
  return [...text.matchAll(pattern)].length;
}

export function bumpSemver(version, kind) {
  const match = VERSION_RE.exec(version);
  if (!match) throw new Error(`Invalid semver: ${version}`);
  if (!BUMP_KINDS.has(kind)) throw new Error(`Invalid bump kind: ${kind}`);
  const parts = match.slice(1).map(Number);
  const index = { major: 0, minor: 1, patch: 2 }[kind];
  parts[index] += 1;
  for (let i = index + 1; i < parts.length; i += 1) parts[i] = 0;
  return parts.join(".");
}

function rootVersionPattern() {
  return /^version = "(\d+\.\d+\.\d+)"$/gm;
}

function bmoonJsDepPattern() {
  return /("f4ah6o\/bmoon@)(\d+\.\d+\.\d+)(")/g;
}

function pipelinePinPattern() {
  return /(buf\.write_string\("@)(\d+\.\d+\.\d+)(\\",\\n\}\\n"\))/g;
}

function readmePinPattern() {
  return /(f4ah6o\/bmoon@)(\d+\.\d+\.\d+)/g;
}

export function currentVersion(rootDir = DEFAULT_ROOT) {
  const source = readText(rootDir, "moon.mod");
  const matches = [...source.matchAll(rootVersionPattern())];
  if (matches.length !== 1) {
    throw new Error(`Expected exactly one version line in moon.mod, found ${matches.length}`);
  }
  return matches[0][1];
}

export function verify(rootDir = DEFAULT_ROOT) {
  const version = currentVersion(rootDir);
  const checks = [
    ["packages/bmoon_js/moon.mod", bmoonJsDepPattern(), "f4ah6o/bmoon dependency"],
    ["pipeline/pipeline.mbt", pipelinePinPattern(), "runtime dependency pin"],
    ["README.md", readmePinPattern(), "README runtime dependency example"],
  ];
  for (const [relPath, pattern, label] of checks) {
    const source = readText(rootDir, relPath);
    const matches = [...source.matchAll(pattern)];
    if (matches.length === 0) {
      throw new Error(`${relPath}: missing ${label}`);
    }
    for (const match of matches) {
      if (match[2] !== version) {
        throw new Error(`${relPath}: ${label} is ${match[2]}, expected ${version}`);
      }
    }
  }
  return version;
}

export function bump(rootDir, kind) {
  const oldVersion = verify(rootDir);
  const newVersion = bumpSemver(oldVersion, kind);
  const updates = [];

  const moonMod = readText(rootDir, "moon.mod");
  const moonModMatches = [...moonMod.matchAll(rootVersionPattern())];
  if (moonModMatches.length !== 1) throw new Error("moon.mod: expected one version line");
  updates.push(["moon.mod", moonMod.replace(rootVersionPattern(), `version = "${newVersion}"`)]);

  for (const [relPath, pattern, label, expectedCount] of [
    ["packages/bmoon_js/moon.mod", bmoonJsDepPattern(), "f4ah6o/bmoon dependency", 1],
    ["pipeline/pipeline.mbt", pipelinePinPattern(), "runtime dependency pin", 1],
    ["README.md", readmePinPattern(), "README runtime dependency example", null],
  ]) {
    const source = readText(rootDir, relPath);
    const matches = [...source.matchAll(pattern)];
    if (matches.length === 0 || (expectedCount !== null && matches.length !== expectedCount)) {
      throw new Error(`${relPath}: unexpected number of ${label} occurrences (${matches.length})`);
    }
    const replacement = relPath === "README.md"
      ? (_, prefix) => `${prefix}${newVersion}`
      : (_, prefix, _old, suffix) => `${prefix}${newVersion}${suffix}`;
    updates.push([relPath, source.replace(pattern, replacement)]);
  }

  for (const [relPath, content] of updates) writeText(rootDir, relPath, content);
  return newVersion;
}

function main(argv) {
  const [command, kind] = argv;
  if (command === "current") {
    console.log(verify());
    return;
  }
  if (command === "verify") {
    console.log(verify());
    return;
  }
  if (command === "bump") {
    if (!kind) throw new Error("Usage: release_version.mjs bump <patch|minor|major>");
    const version = bump(DEFAULT_ROOT, kind);
    verify(DEFAULT_ROOT);
    console.log(version);
    return;
  }
  throw new Error("Usage: release_version.mjs <current|verify|bump> [patch|minor|major]");
}

if (process.argv[1] && path.resolve(process.argv[1]) === SCRIPT_PATH) {
  try {
    main(process.argv.slice(2));
  } catch (error) {
    console.error(error instanceof Error ? error.message : String(error));
    process.exit(1);
  }
}

