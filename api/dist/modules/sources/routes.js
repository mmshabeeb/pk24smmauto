import { z } from 'zod';
import { query } from '../../config/db.js';
import { requireAdmin, requireAuth } from '../../plugins/auth.js';
import { validateExternalUrl } from '../../utils/security.js';
const createSourceSchema = z.object({
    group_name: z.string().min(1).max(120).default('General'),
    name: z.string().min(1).max(160),
    platform: z.enum(['website', 'instagram', 'facebook']),
    source_mode: z.enum(['rss', 'html', 'sitemap', 'meta_api']).default('rss'),
    url: z.string().url(),
    config_json: z.record(z.unknown()).default({}),
    is_active: z.boolean().default(true),
});
const updateSourceSchema = createSourceSchema.partial();
export async function sourcesRoutes(app) {
    app.get('/api/v1/sources', { preHandler: [requireAuth] }, async () => {
        const res = await query(`SELECT id, group_name, name, platform, source_mode, url, config_json, is_active,
              last_fetched_at, last_error, created_at, updated_at
       FROM sources
       ORDER BY group_name ASC, name ASC`);
        return { items: res.rows };
    });
    app.post('/api/v1/sources', { preHandler: [requireAdmin] }, async (request, reply) => {
        const parsed = createSourceSchema.safeParse(request.body);
        if (!parsed.success) {
            return reply.code(400).send({ error: 'Validation failed', details: parsed.error.flatten() });
        }
        if (!validateExternalUrl(parsed.data.url)) {
            return reply.code(400).send({ error: 'URL must be a public HTTP/HTTPS address' });
        }
        const { group_name, name, platform, source_mode, url, config_json, is_active } = parsed.data;
        const res = await query(`INSERT INTO sources (group_name, name, platform, source_mode, url, config_json, is_active)
       VALUES ($1, $2, $3, $4, $5, $6, $7)
       RETURNING *`, [group_name, name, platform, source_mode, url, JSON.stringify(config_json), is_active]);
        return reply.code(201).send(res.rows[0]);
    });
    app.patch('/api/v1/sources/:id', { preHandler: [requireAdmin] }, async (request, reply) => {
        const { id } = request.params;
        const parsed = updateSourceSchema.safeParse(request.body);
        if (!parsed.success) {
            return reply.code(400).send({ error: 'Validation failed', details: parsed.error.flatten() });
        }
        if (parsed.data.url && !validateExternalUrl(parsed.data.url)) {
            return reply.code(400).send({ error: 'URL must be a public HTTP/HTTPS address' });
        }
        const fields = [];
        const values = [];
        let idx = 1;
        for (const [k, v] of Object.entries(parsed.data)) {
            if (v === undefined)
                continue;
            fields.push(`${k} = $${idx++}`);
            values.push(k === 'config_json' ? JSON.stringify(v) : v);
        }
        if (fields.length === 0) {
            return reply.code(400).send({ error: 'No fields to update' });
        }
        fields.push(`updated_at = NOW()`);
        values.push(id);
        const res = await query(`UPDATE sources SET ${fields.join(', ')} WHERE id = $${idx} RETURNING *`, values);
        if (res.rowCount === 0)
            return reply.code(404).send({ error: 'Source not found' });
        return res.rows[0];
    });
    app.delete('/api/v1/sources/:id', { preHandler: [requireAdmin] }, async (request, reply) => {
        const { id } = request.params;
        const res = await query('DELETE FROM sources WHERE id = $1 RETURNING id', [id]);
        if (res.rowCount === 0)
            return reply.code(404).send({ error: 'Source not found' });
        return { deleted: true, id };
    });
}
//# sourceMappingURL=routes.js.map