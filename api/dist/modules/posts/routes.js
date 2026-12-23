import { z } from 'zod';
import { query } from '../../config/db.js';
import { requireAuth } from '../../plugins/auth.js';
import { sendCeleryTask } from '../../queue/celeryPublisher.js';
const updatePostSchema = z.object({
    poster_headline: z.string().min(1).max(300).optional(),
    poster_subheadline: z.string().max(400).optional(),
    category_badge: z.string().max(60).optional(),
    detailed_description: z.string().max(8000).optional(),
    social_caption: z.string().max(2200).optional(),
    x_post_text: z.string().max(280).optional(),
    hashtags: z.array(z.string()).optional(),
    layout_json: z.record(z.unknown()).optional(),
    template_id: z.string().uuid().optional(),
});
const regenerateSchema = z.object({
    mode: z.enum(['full', 'image', 'render']).default('image'),
    image_source: z.enum(['original', 'auto_free', 'pollinations', 'gemini', 'openai']).optional(),
    design_mode: z.enum(['preset', 'claude_preset', 'ai_fresh']).optional(),
    custom_image_prompt: z.string().max(1500).optional(),
    ai_provider: z.enum(['mock', 'pollinations', 'groq', 'openrouter', 'gemini', 'openai', 'anthropic', 'auto_free']).optional(),
    image_provider: z.enum(['mock', 'pollinations', 'gemini', 'openai', 'auto_free']).optional(),
    template_id: z.string().uuid().optional(),
});
const publishSchema = z.object({
    platforms: z.array(z.enum(['instagram', 'facebook', 'x', 'threads'])).min(1),
});
function toBrowserSafeHeroUrl(bgUrl, origUrl) {
    const bg = bgUrl ? String(bgUrl) : '';
    const orig = origUrl ? String(origUrl) : '';
    const chosen = bg || orig;
    if (!chosen)
        return null;
    // Already on our own same-origin domain (/media/ or /api/) -> safe directly
    if (chosen.startsWith('/') || chosen.includes('/media/') || chosen.includes('studio.primekerala24x7.com')) {
        return chosen;
    }
    // External third-party image URL -> route through CORS-safe image proxy for Flutter Web!
    return `/api/v1/image-proxy?url=${encodeURIComponent(chosen)}`;
}
export async function postsRoutes(app) {
    app.get('/api/v1/posts', { preHandler: [requireAuth] }, async (request) => {
        const qs = request.query;
        const limit = Math.min(100, Math.max(1, parseInt(qs.limit || '30', 10) || 30));
        const params = [];
        let where = '';
        if (qs.status && qs.status !== 'all') {
            params.push(qs.status);
            where = `WHERE gp.status = $1`;
        }
        params.push(limit);
        const res = await query(`SELECT gp.*, a.title AS original_title, a.source_url, a.media_url AS orig_media_url, s.name AS source_name
       FROM generated_posts gp
       JOIN raw_articles a ON a.id = gp.raw_article_id
       JOIN sources s ON s.id = a.source_id
       ${where}
       ORDER BY gp.updated_at DESC
       LIMIT $${params.length}`, params);
        const items = res.rows.map((row) => ({
            ...row,
            hero_layer_url: toBrowserSafeHeroUrl(row.bg_image_url, row.orig_media_url),
        }));
        return { items };
    });
    app.get('/api/v1/posts/:id', { preHandler: [requireAuth] }, async (request, reply) => {
        const { id } = request.params;
        const res = await query(`SELECT gp.*, a.title AS original_title, a.body_text AS original_body,
              a.source_url, a.media_url AS orig_media_url, s.name AS source_name, s.platform AS source_platform
       FROM generated_posts gp
       JOIN raw_articles a ON a.id = gp.raw_article_id
       JOIN sources s ON s.id = a.source_id
       WHERE gp.id = $1`, [id]);
        if (res.rowCount === 0)
            return reply.code(404).send({ error: 'Post not found' });
        const row = res.rows[0];
        return {
            ...row,
            hero_layer_url: toBrowserSafeHeroUrl(row.bg_image_url, row.orig_media_url),
        };
    });
    app.patch('/api/v1/posts/:id', { preHandler: [requireAuth] }, async (request, reply) => {
        const { id } = request.params;
        const parsed = updatePostSchema.safeParse(request.body);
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
            values.push(k === 'layout_json' ? JSON.stringify(v) : v);
        }
        if (fields.length === 0)
            return reply.code(400).send({ error: 'No fields to update' });
        fields.push(`updated_at = NOW()`);
        values.push(id);
        const res = await query(`UPDATE generated_posts SET ${fields.join(', ')} WHERE id = $${idx} RETURNING *`, values);
        if (res.rowCount === 0)
            return reply.code(404).send({ error: 'Post not found' });
        return res.rows[0];
    });
    app.post('/api/v1/posts/:id/rewrite', { preHandler: [requireAuth] }, async (request, reply) => {
        const { id } = request.params;
        const body = request.body ?? {};
        const allowed = ['mock', 'pollinations', 'groq', 'openrouter', 'gemini', 'openai', 'anthropic', 'auto_free'];
        const requested = body.ai_provider && allowed.includes(body.ai_provider) ? body.ai_provider : null;
        const mappedProvider = requested === 'auto_free' || !requested ? 'pollinations' : requested;
        const res = await query(`UPDATE generated_posts
       SET status = 'rewriting',
           ai_provider = $2,
           version = version + 1,
           error_message = NULL,
           updated_at = NOW()
       WHERE id = $1
       RETURNING *`, [id, mappedProvider]);
        if (res.rowCount === 0)
            return reply.code(404).send({ error: 'Post not found' });
        await sendCeleryTask('app.tasks.rewriter.run_article_pipeline', { post_id: id, article_id: res.rows[0].raw_article_id }, 'ai');
        return reply.code(202).send(res.rows[0]);
    });
    app.post('/api/v1/posts/:id/regenerate', { preHandler: [requireAuth] }, async (request, reply) => {
        const { id } = request.params;
        const parsed = regenerateSchema.safeParse(request.body ?? {});
        if (!parsed.success) {
            return reply.code(400).send({ error: 'Validation failed', details: parsed.error.flatten() });
        }
        const { mode, image_source, custom_image_prompt, ai_provider, image_provider, template_id } = parsed.data;
        const useAiBg = image_source && image_source !== 'original';
        const effectiveMode = useAiBg ? 'image' : mode;
        const nextStatus = effectiveMode === 'full' ? 'rewriting' : effectiveMode === 'image' ? 'imaging' : 'rendering';
        const resolvedImgProvider = useAiBg ? (image_source === 'auto_free' ? 'pollinations' : image_source) : image_provider;
        const updates = [
            `status = $2`,
            `version = version + 1`,
            `error_message = NULL`,
            `updated_at = NOW()`,
        ];
        const params = [id, nextStatus];
        if (custom_image_prompt) {
            params.push(custom_image_prompt);
            updates.push(`image_prompt = $${params.length}`);
        }
        if (ai_provider) {
            params.push(ai_provider);
            updates.push(`ai_provider = $${params.length}`);
        }
        if (resolvedImgProvider) {
            params.push(resolvedImgProvider);
            updates.push(`image_provider = $${params.length}`);
        }
        if (template_id) {
            params.push(template_id);
            updates.push(`template_id = $${params.length}`);
        }
        const res = await query(`UPDATE generated_posts SET ${updates.join(', ')} WHERE id = $1 RETURNING *`, params);
        if (res.rowCount === 0)
            return reply.code(404).send({ error: 'Post not found' });
        if (effectiveMode === 'full') {
            await sendCeleryTask('app.tasks.rewriter.run_article_pipeline', { post_id: id, article_id: res.rows[0].raw_article_id }, 'ai');
        }
        else if (effectiveMode === 'image') {
            await sendCeleryTask('app.tasks.visual.generate_background_and_render', { post_id: id, reuse_prompt: Boolean(custom_image_prompt) }, 'ai');
        }
        else {
            await sendCeleryTask('app.tasks.renderer.render_poster', { post_id: id }, 'render');
        }
        return reply.code(202).send(res.rows[0]);
    });
    app.post('/api/v1/posts/:id/publish', { preHandler: [requireAuth] }, async (request, reply) => {
        const { id } = request.params;
        const parsed = publishSchema.safeParse(request.body);
        if (!parsed.success) {
            return reply.code(400).send({ error: 'Validation failed', details: parsed.error.flatten() });
        }
        const postRes = await query(`SELECT id, status, final_poster_url FROM generated_posts WHERE id = $1`, [id]);
        if (postRes.rowCount === 0)
            return reply.code(404).send({ error: 'Post not found' });
        if (!postRes.rows[0].final_poster_url) {
            return reply.code(400).send({ error: 'Poster is not rendered yet' });
        }
        const logs = [];
        for (const platform of parsed.data.platforms) {
            const logRes = await query(`INSERT INTO publish_logs (generated_post_id, platform, status)
         VALUES ($1, $2, 'queued')
         RETURNING *`, [id, platform]);
            logs.push(logRes.rows[0]);
            await sendCeleryTask('app.tasks.publisher.publish_to_platform', { publish_log_id: logRes.rows[0].id, post_id: id, platform }, 'publish');
        }
        return reply.code(202).send({ post_id: id, logs });
    });
    app.get('/api/v1/posts/:id/publish-status', { preHandler: [requireAuth] }, async (request) => {
        const { id } = request.params;
        const res = await query(`SELECT id, platform, remote_post_id, remote_url, status, attempts, error_message, published_at, updated_at
       FROM publish_logs
       WHERE generated_post_id = $1
       ORDER BY created_at DESC`, [id]);
        return { items: res.rows };
    });
}
//# sourceMappingURL=routes.js.map