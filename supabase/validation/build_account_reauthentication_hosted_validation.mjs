// Builds the single-request form of account_reauthentication_validation.sql for
// the hosted rollback-only run H1 (docs/ACCOUNT_DELETION_02D.md section 8).
//
//   node supabase/validation/build_account_reauthentication_hosted_validation.mjs <output-file-outside-the-repo>
//
// Uses the bytes Git stores (LF) at HEAD, not the CRLF working tree, so commit
// first. Two edits, as in the established hosted recipe: `\set ON_ERROR_STOP on`
// becomes a comment (a single request stops at the first error and rolls back)
// and `\ir ../migrations/<file>` becomes the migration's text; only that one
// migration is inlined. A read-only select is appended after the ROLLBACK so a
// pass is visible in the last result set.
// Refuses to write unless undoing the edits reproduces the repository file byte
// for byte, the request starts with BEGIN and ends in ROLLBACK, there is no
// COMMIT anywhere, and nothing touches the migration history, deletes, updates
// or truncates, alters roles or the system, or loads extensions.
import { createHash } from 'node:crypto';
import { writeFileSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import { dirname, resolve, relative, isAbsolute } from 'node:path';
import { fileURLToPath } from 'node:url';

const MIGRATION_FILE = '20261202120000_account_reauthentication.sql';
const repo = resolve(dirname(fileURLToPath(import.meta.url)), '..', '..');
const out = process.argv[2];
const sourceRef = process.argv[3] ?? 'HEAD';
if (!out) throw new Error('usage: build_account_reauthentication_hosted_validation.mjs <output-file-outside-the-repo> [git-ref]');
const rel = relative(repo, resolve(out));
if (!rel.startsWith('..') && !isAbsolute(rel)) throw new Error('write the output outside the repository');

const sha = (s) => createHash('sha256').update(s, 'utf8').digest('hex');
const show = (p) => execFileSync('git', ['-C', repo, 'show', `${sourceRef}:${p}`], { encoding: 'utf8' });
const migration = show(`supabase/migrations/${MIGRATION_FILE}`);
const validation = show('supabase/validation/account_reauthentication_validation.sql');
const SET = '\\set ON_ERROR_STOP on';
const IR = `\\ir ../migrations/${MIGRATION_FILE}`;
const SET_NOTE = '-- ' + SET + ' (single request: the request stops at the first error and rolls back)';
const TAIL = '-- APPENDED (wrapper only): read-only proof that the rollback left nothing\n' +
  "select 'PASS rolled back, 02D objects absent: ' || (to_regclass('public.account_reauth_challenges') is null\n" +
  "  and to_regprocedure('public.account_storage_objects(uuid)') is null)::text as result;\n";

if (!validation.includes(SET + '\n') || !validation.includes(IR + '\n')) throw new Error('validation shape changed');
if ((validation.match(/^\\ir /gm) ?? []).length !== 1) throw new Error('exactly one migration may be included');
if ((validation.match(/^\\/gm) ?? []).length !== 2) throw new Error('an unexpected psql meta-command is present');

const hosted = validation.replace(SET, SET_NOTE)
  .replace(IR, () => '-- BEGIN inlined ' + IR.slice(4) + ' sha256 ' + sha(migration) + '\n' + migration + '-- END inlined migration') +
  TAIL;
const undone = hosted.slice(0, hosted.length - TAIL.length)
  .replace(SET_NOTE, SET)
  .replace(/-- BEGIN inlined [^\n]*\n[\s\S]*?-- END inlined migration/, IR);
if (undone !== validation) throw new Error('round trip differs from the repository file');
const inlined = hosted.match(/-- BEGIN inlined [^\n]*\n([\s\S]*?)-- END inlined migration/)[1];
if (sha(inlined) !== sha(migration)) throw new Error('inlined migration differs');

// Whole-text checks, $...$ bodies included (lower-cased; comments, then string
// literals such as has_table_privilege's privilege list, removed).
const code = hosted.replace(/--[^\n]*/g, '').replace(/'(?:[^']|'')*'/g, "''").toLowerCase();
const forbiddenAnywhere = [
  /\bcommit\b/, /\bsupabase_migrations\.schema_migrations\b[^;]*\b(insert|update|delete)\b/,
  /\b(insert\s+into|update|delete\s+from|truncate)\s+supabase_migrations\b/,
  /\bdelete\s+from\b/, /\btruncate\b/, /\bdrop\s+(table|function|schema|role|policy|trigger|index)\b/,
  /\balter\s+(role|system|database|user)\b/, /\bcreate\s+extension\b/, /\bnotify\b/, /\bcopy\b/,
  /\bnet\.http/, /\bdblink\b/, /\bset\s+(local\s+)?session\s+authorization\b/,
];
for (const pattern of forbiddenAnywhere) {
  if (pattern.test(code)) throw new Error(`forbidden statement present: ${pattern}`);
}
const updates = [...code.matchAll(/\bupdate\s+([a-z_."]+)/g)].map((m) => m[1]);
if (updates.some((target) => target !== 'public.account_reauth_challenges')) {
  throw new Error(`an UPDATE outside the new table: ${updates.join(', ')}`);
}

// Top-level statements outside $...$ bodies, by their first words.
const stripped = hosted.replace(/\$([a-z_]*)\$[\s\S]*?\$\1\$/g, '$$$$').replace(/--[^\n]*/g, '');
const firsts = stripped.split(';').map((s) => s.trim()).filter(Boolean)
  .map((s) => s.split(/\s+/).slice(0, 2).join(' ').toLowerCase());
if (firsts[0] !== 'begin') throw new Error('does not start with BEGIN');
if (firsts[firsts.length - 2] !== 'rollback') throw new Error('ROLLBACK is not the last statement before the appended select');
if (firsts.filter((f) => f === 'rollback').length !== 1) throw new Error('exactly one ROLLBACK expected');
const allowed = /^(begin|set local|do \$\$|create table|alter table|revoke all|create function|grant execute|reset role|select '|rollback)/;
const unexpected = firsts.filter((f) => !allowed.test(f));
if (unexpected.length) throw new Error(`unexpected top-level statements: ${unexpected.join(' | ')}`);

writeFileSync(out, hosted);
const counts = {};
for (const f of firsts) counts[f] = (counts[f] ?? 0) + 1;
console.log('source ref:                 ', sourceRef);
console.log('migration sha256 (Git, LF): ', sha(migration));
console.log('validation sha256 (Git, LF):', sha(validation));
console.log('single-file sha256:         ', sha(hosted));
console.log('top-level statements:', JSON.stringify(counts));
console.log('written:', out);
