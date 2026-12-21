import { query } from '../../config/db.js';
import { requireAuth } from '../../plugins/auth.js';
import { sendCeleryTask } from '../../queue/celeryPublisher.js';
import { validateExternalUrl } from '../../utils/security.js';
export async function feedRoutes(app) {
    // CORS-safe image proxy so Flutter Web CanvasKit renders external news photos cleanly
    app.get('/api/v1/image-proxy', async (request, reply) => {
        const qs = request.query;
        const target = qs.url || '';
        if (!target || !validateExternalUrl(target)) {
            return reply.code(400).send({ error: 'Invalid or disallowed image URL' });
        }
        try {
            const upstream = await fetch(target, {
                headers: { 'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) PK24-NewsBot/1.0' },
                redirect: 'follow',
            });
            if (!upstream.ok) {
                return reply.code(502).send({ error: `Upstream HTTP ${upstream.status}` });
            }
            const contentType = upstream.headers.get('content-type') || 'image/jpeg';
            if (!contentType.startsWith('image/')) {
                return reply.code(400).send({ error: 'Target URL is not an image' });
            }
            const buf = Buffer.from(await upstream.arrayBuffer());
            reply.header('Content-Type', contentType);
            reply.header('Cache-Control', 'public, max-age=3600');
            reply.header('Access-Control-Allow-Origin', '*');
            return reply.send(buf);
        }
        catch {
            return reply.code(502).send({ error: 'Failed to fetch image' });
        }
    });
    app.post('/api/v1/feed/refresh', { preHandler: [requireAuth] }, async (request, reply) => {
        const activeSources = await query(`SELECT id FROM sources WHERE is_active = TRUE`);
        if (activeSources.rowCount === 0) {
            return reply.code(400).send({ error: 'No active sources configured' });
        }
        const jobRes = await query(`INSERT INTO jobs (job_type, status, total_items, created_by, started_at)
       VALUES ('feed_refresh', 'queued', $1, $2, NOW())
       RETURNING id, job_type, status, total_items, processed_items, failed_items, created_at`, [activeSources.rowCount, request.user?.id ?? null]);
        const job = jobRes.rows[0];
        await sendCeleryTask('app.tasks.scraper.refresh_all_sources', { job_id: job.id }, 'scrape');
        return reply.code(202).send({ job_id: job.id, job });
    });
    app.get('/api/v1/feed/status/:jobId', { preHandler: [requireAuth] }, async (request, reply) => {
        const { jobId } = request.params;
        const res = await query(`SELECT * FROM jobs WHERE id = $1`, [jobId]);
        if (res.rowCount === 0)
            return reply.code(404).send({ error: 'Job not found' });
        return res.rows[0];
    });
    app.get('/api/v1/articles', { preHandler: [requireAuth] }, async (request) => {
        const qs = request.query;
        const status = qs.status || 'pending';
        const page = Math.max(1, parseInt(qs.page || '1', 10) || 1);
        const limit = Math.min(100, Math.max(1, parseInt(qs.limit || '20', 10) || 20));
        const offset = (page - 1) * limit;
        const conditions = [];
        const params = [];
        if (status !== 'all') {
            params.push(status);
            conditions.push(`a.status = $${params.length}`);
        }
        if (qs.platform && ['website', 'instagram', 'facebook'].includes(qs.platform)) {
            params.push(qs.platform);
            conditions.push(`s.platform = $${params.length}`);
        }
        if (qs.source_id) {
            params.push(qs.source_id);
            conditions.push(`a.source_id = $${params.length}`);
        }
        const where = conditions.length > 0 ? `WHERE ${conditions.join(' AND ')}` : '';
        const countRes = await query(`SELECT COUNT(*)::int AS total FROM raw_articles a JOIN sources s ON s.id = a.source_id ${where}`, params);
        params.push(limit, offset);
        const rowsRes = await query(`SELECT a.id, a.source_id, s.name AS source_name, s.platform AS source_platform,
              a.title, a.body_text, a.media_url, a.stored_thumb_url, a.source_url,
              a.published_at, a.status, a.fetched_at,
              gp.id AS generated_post_id, gp.status AS post_status, gp.final_poster_url
       FROM raw_articles a
       JOIN sources s ON s.id = a.source_id
       LEFT JOIN LATERAL (
         SELECT id, status, final_poster_url
         FROM generated_posts
         WHERE raw_article_id = a.id
         ORDER BY created_at DESC
         LIMIT 1
       ) gp ON TRUE
       ${where}
       ORDER BY COALESCE(a.published_at, a.fetched_at) DESC
       LIMIT $${params.length - 1} OFFSET $${params.length}`, params);
        const items = rowsRes.rows.map((row) => ({
            ...row,
            stored_thumb_url: row.stored_thumb_url ||
                (row.media_url ? `/api/v1/image-proxy?url=${encodeURIComponent(String(row.media_url))}` : null),
        }));
        return {
            items,
            page,
            limit,
            total: countRes.rows[0].total,
        };
    });
}
//# sourceMappingURL=routes.js.map