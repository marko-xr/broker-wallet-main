// Builds the single-request form of whatsapp_otp_delivery_ledger_validation.sql
// for the hosted rollback-only run (activation step S1, docs/PHONE_AUTH_WHATSAPP.md).
//
//   node supabase/validation/build_whatsapp_otp_hosted_validation.mjs <output-file-outside-the-repo>
//
// Uses the bytes Git stores (LF) at HEAD, not the CRLF working tree. Two edits,
// as in the established hosted recipe: `\set ON_ERROR_STOP on` becomes a comment
// (a single request stops at the first error anyway) and
// `\ir ../migrations/<file>` becomes the migration's text. A read-only select is
// appended after the ROLLBACK so a pass is visible in the last result set.
// Refuses to write unless undoing the edits reproduces the repository file
// byte for byte, and prints the top-level statements for review.
import { createHash } from 'node:crypto';
import { writeFileSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import { dirname, resolve, relative, isAbsolute } from 'node:path';
import { fileURLToPath } from 'node:url';

const repo = resolve(dirname(fileURLToPath(import.meta.url)), '..', '..');
const out = process.argv[2];
if (!out) throw new Error('usage: build_whatsapp_otp_hosted_validation.mjs <output-file-outside-the-repo>');
const rel = relative(repo, resolve(out));
if (!rel.startsWith('..') && !isAbsolute(rel)) throw new Error('write the output outside the repository');

const sha = (s) => createHash('sha256').update(s, 'utf8').digest('hex');
const show = (p) => execFileSync('git', ['-C', repo, 'show', `HEAD:${p}`], { encoding: 'utf8' });
const migration = show('supabase/migrations/20261201120000_whatsapp_otp_delivery_ledger.sql');
const validation = show('supabase/validation/whatsapp_otp_delivery_ledger_validation.sql');
const SET = '\\set ON_ERROR_STOP on';
const IR = '\\ir ../migrations/20261201120000_whatsapp_otp_delivery_ledger.sql';
const SET_NOTE = '-- ' + SET + ' (single request: the request stops at the first error)';
const TAIL = "-- APPENDED (wrapper only): read-only proof that the rollback left nothing\n" +
  "select 'PASS rolled back, ledger absent: ' || (to_regclass('public.whatsapp_otp_ledger') is null)::text as result;\n";
if (!validation.includes(SET + '\n') || !validation.includes(IR + '\n')) throw new Error('validation shape changed');

const hosted = validation.replace(SET, SET_NOTE)
  .replace(IR, () => '-- BEGIN inlined ' + IR.slice(4) + ' sha256 ' + sha(migration) + '\n' + migration + '-- END inlined migration') +
  TAIL;
const undone = hosted.slice(0, hosted.length - TAIL.length)
  .replace(SET_NOTE, SET)
  .replace(/-- BEGIN inlined [^\n]*\n[\s\S]*?-- END inlined migration/, IR);
if (undone !== validation) throw new Error('round trip differs from the repository file');
const inlined = hosted.match(/-- BEGIN inlined [^\n]*\n([\s\S]*?)-- END inlined migration/)[1];
if (sha(inlined) !== sha(migration)) throw new Error('inlined migration differs');

// Top-level statements outside $...$ bodies, by their first words.
const stripped = hosted.replace(/\$([a-z_]*)\$[\s\S]*?\$\1\$/g, '$$$$').replace(/--[^\n]*/g, '');
const firsts = stripped.split(';').map((s) => s.trim()).filter(Boolean)
  .map((s) => s.split(/\s+/).slice(0, 2).join(' ').toLowerCase());
if (firsts.some((f) => /^(commit|notify|truncate|copy|create extension|alter system|vacuum)/.test(f))) {
  throw new Error('a forbidden top-level statement is present');
}
if (firsts[0] !== 'begin;' && !firsts[0].startsWith('begin')) throw new Error('does not start with BEGIN');
if (firsts[firsts.length - 2] !== 'rollback') throw new Error('ROLLBACK is not the last statement before the appended select');

writeFileSync(out, hosted);
const counts = {};
for (const f of firsts) counts[f] = (counts[f] ?? 0) + 1;
console.log('migration sha256 (Git, LF): ', sha(migration));
console.log('validation sha256 (Git, LF):', sha(validation));
console.log('single-file sha256:         ', sha(hosted));
console.log('top-level statements:', JSON.stringify(counts));
console.log('written:', out);
