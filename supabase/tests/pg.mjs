// A throw-away PostgreSQL for tests: the real migrations, the real roles, no network.
import { execFile, execFileSync, spawnSync } from 'node:child_process'; import { mkdtempSync, readdirSync, readFileSync, rmSync, chownSync } from 'node:fs'; import { tmpdir } from 'node:os'; import { join } from 'node:path'; import { fileURLToPath } from 'node:url';
const here = fileURLToPath(new URL('..', import.meta.url)), root = process.getuid?.() === 0;
const bin = process.env.PG_BIN || (() => { const v = readdirSync('/usr/lib/postgresql').sort((a, b) => b - a)[0]; return `/usr/lib/postgresql/${v}/bin`; })();
const as = (cmd, args) => (root ? ['runuser', ['-u', 'postgres', '--', cmd, ...args]] : [cmd, args]);
export function start() {
  const dir = mkdtempSync(join(tmpdir(), 'scpg')); if (root) { const id = Number(execFileSync('id', ['-u', 'postgres']).toString()); chownSync(dir, id, id); }
  const run = (c, a) => { const [x, y] = as(join(bin, c), a), r = spawnSync(x, y, { stdio: ['ignore', 'ignore', 'pipe'], cwd: '/tmp' }); if (r.status) throw new Error(c + ': ' + r.stderr); };
  run('initdb', ['-D', dir + '/d', '-U', 'postgres', '-A', 'trust', '--no-sync']); run('pg_ctl', ['-D', dir + '/d', '-o', `-k ${dir} -c listen_addresses='' -c fsync=off`, '-w', '-l', dir + '/log', 'start']);
  const psql = (sql, role, user) => new Promise((ok, no) => {
    const [x, y] = as(join(bin, 'psql'), ['-h', dir, '-U', 'postgres', '-X', '-q', '-t', '-A', '-v', 'ON_ERROR_STOP=1', '-f', '-']);
    const c = execFile(x, y, { cwd: '/tmp', maxBuffer: 1e8 }, (e, o, err) => (e ? no(Object.assign(new Error((/ERROR:\s+(.*)/.exec(err) || [, err])[1]), { sql: true })) : ok(o.trim())));
    c.stdin.end((user ? `select set_config('request.jwt.claim.sub', '${user}', false) \\g /dev/null\n` : '') + (role ? `set role ${role};\n` : '') + sql + '\n');
  });
  const file = (f) => psql(readFileSync(join(here, f), 'utf8'));
  return {
    psql, file, migrate: async () => { await file('tests/stub.sql'); for (const f of readdirSync(join(here, 'migrations')).sort()) await file('migrations/' + f); },
    rpc: async (fn, p, role = 'service_role') => { if (!/^api_[a-z_]+$/.test(fn)) throw new Error('fn'); const o = await psql(`select public.${fn}($swc$${JSON.stringify(p)}$swc$::jsonb);`, role); return o ? JSON.parse(o) : null; },
    stop: () => { try { run('pg_ctl', ['-D', dir + '/d', '-m', 'immediate', 'stop']); } catch {} rmSync(dir, { recursive: true, force: true }); },
  };
}
