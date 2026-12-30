#!/usr/bin/env node
import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';

function mulberry32(seed) {
  let a = seed >>> 0;
  return function next() {
    a |= 0;
    a = (a + 0x6d2b79f5) | 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

function randInt(rng, lo, hi) {
  return lo + Math.floor(rng() * (hi - lo + 1));
}

function emitUnitBlock(id, rng, depCall) {
  const c1 = randInt(rng, 3, 29);
  const c2 = randInt(rng, 5, 47);
  const c3 = randInt(rng, 2, 13);
  const depLine = depCall
    ? `  let base = ${depCall}(n, k)\n`
    : `  let base = n * ${c1} + k * ${c2}\n`;
  return [
    `pub const K_${id}: i32 = ${c1 + c2}`,
    `pub struct Rec_${id} {`,
    `  x: i32,`,
    `  y: i32,`,
    `  tag: i32,`,
    `}`,
    `pub enum Op_${id} {`,
    `  Add(i32),`,
    `  Scale(i32, i32),`,
    `  Zero,`,
    `}`,
    `pub fn eval_op_${id}(op: Op_${id}, r: Rec_${id}) -> i32 {`,
    `  match op {`,
    `    .Add(v) => r.x + r.y + v + K_${id},`,
    `    .Scale(a, b) => r.x * a + r.y * b + r.tag,`,
    `    .Zero => r.tag,`,
    `  }`,
    `}`,
    `pub fn compute_${id}(n: i32, k: i32) -> i32 {`,
    depLine.trimEnd(),
    `  let mut acc: i32 = base`,
    `  let mut i: i32 = 0`,
    `  while i < ${c3} {`,
    `    let r = Rec_${id} { x: acc + i, y: k + ${c1}, tag: i }`,
    `    let op: Op_${id} = if i % 2 == 0 { .Add(i + 1) } else { .Scale(2, 3) }`,
    `    acc = (acc + eval_op_${id}(op, r)) % 1000003`,
    `    i = i + 1`,
    `  }`,
    `  acc`,
    `}`,
  ];
}

function emitTestBlock(id) {
  return [
    `test "unit_${id}_sanity" {`,
    `  let v = compute_${id}(7, 11)`,
    `  assert v >= -1000003`,
    `}`,
  ];
}

export function generateCorpus({ outDir, lines, topology, seed = 20261230 }) {
  fs.rmSync(outDir, { recursive: true, force: true });
  fs.mkdirSync(outDir, { recursive: true });
  const rng = mulberry32(seed);
  const unitLines = 30;
  const testLines = 4;
  const syntaxCounts = {
    structs: 0,
    enums: 0,
    consts: 0,
    fns: 0,
    tests: 0,
    blank_lines: 0,
    comment_lines: 0,
  };
  const files = [];

  if (topology === 'single_file') {
    const out = ['namespace perf.single'];
    let uid = 0;
    while (out.length + unitLines <= lines) {
      const prev = uid > 0 && uid % 4 === 0 ? `compute_${uid - 1}` : null;
      out.push(...emitUnitBlock(uid, rng, prev));
      syntaxCounts.structs += 1;
      syntaxCounts.enums += 1;
      syntaxCounts.consts += 1;
      syntaxCounts.fns += 2;
      if ((uid === 0 || uid % 50 === 0) && out.length + testLines <= lines) {
        out.push(...emitTestBlock(uid));
        syntaxCounts.tests += 1;
      }
      uid += 1;
    }
    while (out.length < lines) {
      out.push(`pub const PAD_CONST_${out.length}: i32 = ${randInt(rng, 1, 999)}`);
      syntaxCounts.consts += 1;
    }
    const rel = 'single.blood';
    fs.writeFileSync(path.join(outDir, rel), out.join('\n') + '\n', 'utf8');
    files.push(rel);
  } else if (topology === 'many_files') {
    const fileCount = lines <= 1000 ? 8 : lines <= 10000 ? 80 : 400;
    const perFile = Math.floor(lines / fileCount);
    let rem = lines - perFile * fileCount;
    let uid = 0;
    for (let f = 0; f < fileCount; f++) {
      const target = perFile + (rem > 0 ? 1 : 0);
      if (rem > 0) rem -= 1;
      const pkgIdx = Math.floor(f / 4);
      const out = [`namespace perf.many${pkgIdx}`];
      while (out.length + unitLines <= target) {
        out.push(...emitUnitBlock(uid, rng, null));
        syntaxCounts.structs += 1;
        syntaxCounts.enums += 1;
        syntaxCounts.consts += 1;
        syntaxCounts.fns += 2;
        if ((uid === 0 || uid % 50 === 0) && out.length + testLines <= target) {
          out.push(...emitTestBlock(uid));
          syntaxCounts.tests += 1;
        }
        uid += 1;
      }
      while (out.length < target) {
        out.push(`pub const C_${f}_${out.length}: i32 = ${randInt(rng, 1, 999)}`);
        syntaxCounts.consts += 1;
      }
      const subDir = path.join(outDir, `pkg_${String(pkgIdx).padStart(3, '0')}`);
      fs.mkdirSync(subDir, { recursive: true });
      const rel = `pkg_${String(pkgIdx).padStart(3, '0')}/mod_${String(f).padStart(4, '0')}.blood`;
      fs.writeFileSync(path.join(outDir, rel), out.join('\n') + '\n', 'utf8');
      files.push(rel);
    }
  } else if (topology === 'dep_dag') {
    const layers = 4;
    const perLayer = lines <= 1000 ? 2 : lines <= 10000 ? 5 : 10;
    const totalPkgs = layers * perLayer;
    const perPkg = Math.floor(lines / totalPkgs);
    let rem = lines - perPkg * totalPkgs;
    let uid = 0;
    const layerEntryFns = Array.from({ length: layers }, () => []);

    for (let l = 0; l < layers; l++) {
      for (let p = 0; p < perLayer; p++) {
        const target = perPkg + (rem > 0 ? 1 : 0);
        if (rem > 0) rem -= 1;
        const ns = `perf.l${l}p${p}`;
        const out = [`namespace ${ns}`];
        const prevLayer = l > 0 ? layerEntryFns[l - 1] : [];
        let firstUid = -1;
        while (out.length + unitLines <= target) {
          const depCall = prevLayer.length > 0 ? prevLayer[(uid + p) % prevLayer.length] : null;
          out.push(...emitUnitBlock(uid, rng, depCall));
          if (firstUid < 0) firstUid = uid;
          syntaxCounts.structs += 1;
          syntaxCounts.enums += 1;
          syntaxCounts.consts += 1;
          syntaxCounts.fns += 2;
          if ((uid === 0 || uid % 50 === 0) && out.length + testLines <= target) {
            out.push(...emitTestBlock(uid));
            syntaxCounts.tests += 1;
          }
          uid += 1;
        }
        while (out.length < target) {
          out.push(`pub const D_${l}_${p}_${out.length}: i32 = ${randInt(rng, 1, 999)}`);
          syntaxCounts.consts += 1;
        }
        if (firstUid >= 0) {
          layerEntryFns[l].push(`${ns}.compute_${firstUid}`);
        }
        const subDir = path.join(outDir, `l${l}_p${p}`);
        fs.mkdirSync(subDir, { recursive: true });
        const rel = `l${l}_p${p}/main.blood`;
        fs.writeFileSync(path.join(outDir, rel), out.join('\n') + '\n', 'utf8');
        files.push(rel);
      }
    }
  } else {
    throw new Error(`unknown topology: ${topology}`);
  }

  files.sort();
  const h = crypto.createHash('sha256');
  let actualLines = 0;
  let actualBytes = 0;
  for (const rel of files) {
    const content = fs.readFileSync(path.join(outDir, rel), 'utf8');
    h.update(rel);
    h.update('\0');
    h.update(content);
    h.update('\0');
    actualBytes += Buffer.byteLength(content, 'utf8');
    actualLines += content.split('\n').length - 1;
  }

  return {
    seed,
    topology,
    target_lines: lines,
    actual_lines: actualLines,
    actual_bytes: actualBytes,
    file_count: files.length,
    input_sha256: h.digest('hex'),
    syntax_counts: syntaxCounts,
  };
}

if (import.meta.url === `file://${process.argv[1]}`) {
  const args = process.argv.slice(2);
  let outDir = '';
  let lines = 1000;
  let topology = 'single_file';
  let seed = 20261230;
  for (let i = 0; i < args.length; i++) {
    if (args[i] === '--out') outDir = args[++i];
    else if (args[i] === '--lines') lines = parseInt(args[++i], 10);
    else if (args[i] === '--topology') topology = args[++i];
    else if (args[i] === '--seed') seed = parseInt(args[++i], 10);
  }
  if (!outDir) {
    console.error('Usage: gen_corpus.mjs --out <dir> --lines <1000|10000|100000> --topology <single_file|many_files|dep_dag> [--seed <int>]');
    process.exit(2);
  }
  const meta = generateCorpus({ outDir, lines, topology, seed });
  console.log(JSON.stringify(meta, null, 2));
}
