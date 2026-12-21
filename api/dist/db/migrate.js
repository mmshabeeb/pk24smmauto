import fs from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { pool } from '../config/db.js';
const __dirname = path.dirname(fileURLToPath(import.meta.url));
async function runMigrations() {
    const migrationsDir = path.join(__dirname, 'migrations');
    await pool.query(`
    CREATE TABLE IF NOT EXISTS schema_migrations (
      filename VARCHAR(255) PRIMARY KEY,
      applied_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
    );
  `);
    const files = (await fs.readdir(migrationsDir)).filter((f) => f.endsWith('.sql')).sort();
    for (const file of files) {
        const check = await pool.query('SELECT 1 FROM schema_migrations WHERE filename = $1', [file]);
        if (check.rowCount && check.rowCount > 0) {
            console.log(`[migrate] Skipping already applied: ${file}`);
            continue;
        }
        const sql = await fs.readFile(path.join(migrationsDir, file), 'utf8');
        console.log(`[migrate] Applying ${file}...`);
        const client = await pool.connect();
        try {
            await client.query('BEGIN');
            await client.query(sql);
            await client.query('INSERT INTO schema_migrations (filename) VALUES ($1)', [file]);
            await client.query('COMMIT');
            console.log(`[migrate] Applied ${file}`);
        }
        catch (err) {
            await client.query('ROLLBACK');
            throw err;
        }
        finally {
            client.release();
        }
    }
}
runMigrations()
    .then(async () => {
    await pool.end();
    process.exit(0);
})
    .catch(async (err) => {
    console.error('[migrate] Failed:', err);
    await pool.end();
    process.exit(1);
});
//# sourceMappingURL=migrate.js.map