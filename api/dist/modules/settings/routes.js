import { z } from 'zod';
import { query } from '../../config/db.js';
import { uploadMedia } from '../../config/s3.js';
import { requireAdmin, requireAuth } from '../../plugins/auth.js';
import { encryptSecret, decryptSecret } from '../../utils/security.js';
const brandSchema = z.object({
    brand_name: z.string().min(1).max(120).optional(),
    logo_url: z.string().url().nullable().optional(),
    primary_color: z.string().regex(/^#[0-9a-fA-F]{6}$/).optional(),
    accent_color: z.string().regex(/^#[0-9a-fA-F]{6}$/).optional(),
    default_rewrite_provider: z.enum(['mock', 'gemini', 'openai', 'anthropic']).optional(),
    default_image_provider: z.enum(['mock', 'gemini', 'openai']).optional(),
    rewrite_system_prompt: z.string().min(10).max(8000).optional(),
    few_shot_examples_json: z.array(z.record(z.unknown())).optional(),
    default_template_id: z.string().uuid().nullable().optional(),
});
const socialAccountSchema = z.object({
    platform: z.enum(['instagram', 'facebook', 'x', 'threads']),
    account_name: z.string().min(1).max(120),
    remote_account_id: z.string().min(1).max(160),
    access_token: z.string().min(5),
});
export async function settingsRoutes(app) {
    app.get('/api/v1/settings/brand', { preHandler: [requireAuth] }, async () => {
        const res = await query(`SELECT * FROM brand_settings WHERE key = 'default' LIMIT 1`);
        const templates = await query(`SELECT * FROM poster_templates ORDER BY is_default DESC, name ASC`);
        return {
            brand: res.rows[0] ?? null,
            templates: templates.rows,
        };
    });
    app.put('/api/v1/settings/brand', { preHandler: [requireAdmin] }, async (request, reply) => {
        const parsed = brandSchema.safeParse(request.body);
        if (!parsed.success) {
            return reply.code(400).send({ error: 'Validation failed', details: parsed.error.flatten() });
        }
        const fields = [];
        const values = [];
        let idx = 1;
        for (const [k, v] of Object.entries(parsed.data)) {
            if (v === undefined)
                continue;
            fields.push(`${k} = $${idx++}`);
            values.push(k === 'few_shot_examples_json' ? JSON.stringify(v) : v);
        }
        if (fields.length === 0)
            return reply.code(400).send({ error: 'No fields to update' });
        fields.push(`updated_at = NOW()`);
        const res = await query(`UPDATE brand_settings SET ${fields.join(', ')} WHERE key = 'default' RETURNING *`, values);
        return { brand: res.rows[0] };
    });
    app.post('/api/v1/settings/brand/logo', { preHandler: [requireAdmin] }, async (request, reply) => {
        const data = await request.file();
        if (!data)
            return reply.code(400).send({ error: 'No file uploaded' });
        if (!['image/png', 'image/jpeg', 'image/webp', 'image/svg+xml'].includes(data.mimetype)) {
            return reply.code(400).send({ error: 'Only PNG, JPEG, WebP, or SVG logos are supported' });
        }
        const buf = await data.toBuffer();
        const ext = data.mimetype.split('/')[1].replace('svg+xml', 'svg');
        const url = await uploadMedia(`brand/logo-${Date.now()}.${ext}`, buf, data.mimetype);
        await query(`UPDATE brand_settings SET logo_url = $1, updated_at = NOW() WHERE key = 'default'`, [url]);
        return { logo_url: url };
    });
    app.get('/api/v1/settings/social-accounts', { preHandler: [requireAdmin] }, async () => {
        const res = await query(`SELECT id, platform, account_name, remote_account_id, token_expires_at, is_active, updated_at
       FROM social_accounts
       ORDER BY platform ASC, account_name ASC`);
        return { items: res.rows };
    });
    app.post('/api/v1/settings/social-accounts', { preHandler: [requireAdmin] }, async (request, reply) => {
        const parsed = socialAccountSchema.safeParse(request.body);
        if (!parsed.success) {
            return reply.code(400).send({ error: 'Validation failed', details: parsed.error.flatten() });
        }
        const { platform, account_name, remote_account_id, access_token } = parsed.data;
        const encrypted = encryptSecret(access_token);
        const res = await query(`INSERT INTO social_accounts (platform, account_name, remote_account_id, access_token_enc)
       VALUES ($1, $2, $3, $4)
       ON CONFLICT (platform, remote_account_id)
       DO UPDATE SET account_name = EXCLUDED.account_name,
                     access_token_enc = EXCLUDED.access_token_enc,
                     is_active = TRUE,
                     updated_at = NOW()
       RETURNING id, platform, account_name, remote_account_id, is_active, updated_at`, [platform, account_name, remote_account_id, encrypted]);
        return reply.code(201).send(res.rows[0]);
    });
    app.post('/api/v1/settings/social-accounts/:id/verify', { preHandler: [requireAdmin] }, async (request, reply) => {
        const { id } = request.params;
        const accRes = await query(`SELECT id, platform, account_name, remote_account_id, access_token_enc FROM social_accounts WHERE id = $1`, [id]);
        if (accRes.rowCount === 0)
            return reply.code(404).send({ error: 'Social account not found' });
        const acc = accRes.rows[0];
        try {
            const token = decryptSecret(acc.access_token_enc);
            const accId = encodeURIComponent(acc.remote_account_id);
            let url = '';
            if (acc.platform === 'threads') {
                url = `https://graph.threads.net/v1.0/${accId}?fields=id,username,name&access_token=${encodeURIComponent(token)}`;
            }
            else if (acc.platform === 'instagram') {
                url = `https://graph.facebook.com/v21.0/${accId}?fields=id,username,name&access_token=${encodeURIComponent(token)}`;
            }
            else if (acc.platform === 'facebook') {
                url = `https://graph.facebook.com/v21.0/${accId}?fields=id,name&access_token=${encodeURIComponent(token)}`;
            }
            else {
                return reply.send({ ok: true, platform: acc.platform, note: 'Token stored (manual verification required for X).' });
            }
            const r = await fetch(url);
            const data = await r.json();
            if (!r.ok) {
                return reply.code(400).send({ ok: false, error: data?.error?.message || `Meta API HTTP ${r.status}` });
            }
            return { ok: true, platform: acc.platform, profile: data };
        }
        catch (err) {
            return reply.code(400).send({ ok: false, error: err instanceof Error ? err.message : 'Verification failed' });
        }
    });
    app.delete('/api/v1/settings/social-accounts/:id', { preHandler: [requireAdmin] }, async (request, reply) => {
        const { id } = request.params;
        try {
            const res = await query(`DELETE FROM social_accounts WHERE id = $1 RETURNING id`, [id]);
            if (res.rowCount === 0)
                return reply.code(404).send({ error: 'Social account not found' });
            return reply.send({ deleted: true, id });
        }
        catch (err) {
            return reply.code(500).send({ error: err instanceof Error ? err.message : 'Failed to disconnect account' });
        }
    });
    app.post('/api/v1/settings/social-accounts/:id/delete', { preHandler: [requireAdmin] }, async (request, reply) => {
        const { id } = request.params;
        try {
            const res = await query(`DELETE FROM social_accounts WHERE id = $1 RETURNING id`, [id]);
            if (res.rowCount === 0)
                return reply.code(404).send({ error: 'Social account not found' });
            return reply.send({ deleted: true, id });
        }
        catch (err) {
            return reply.code(500).send({ error: err instanceof Error ? err.message : 'Failed to disconnect account' });
        }
    });
}
//# sourceMappingURL=routes.js.map