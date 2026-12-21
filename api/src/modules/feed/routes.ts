import type { FastifyInstance } from 'fastify';
import { query } from '../../config/db.js';
import { requireAuth } from '../../plugins/auth.js';
import { sendCeleryTask } from '../../queue/celeryPublisher.js';

export async function feedRoutes(app: FastifyInstance) {
  app.post('/api/v1/feed/refresh', { preHandler: [requireAuth] }, async (request, reply) => {
    const activeSources = await query(
      `SELECT id FROM sources WHERE is_active = TRUE`
    );
    if (activeSources.rowCount === 0) {
      return reply.code(400).send({ error: 'No active sources configured' });
    }

    const jobRes = await query(
      `INSERT INTO jobs (job_type, status, total_items, created_by, started_at)
       VALUES ('feed_refresh', 'queued', $1, $2, NOW())
       RETURNING id, job_type, status, total_items, processed_items, failed_items, created_at`,
      [activeSources.rowCount, request.user?.id ?? null]
    );
    const job = jobRes.rows[0];

    await sendCeleryTask(
      'app.tasks.scraper.refresh_all_sources',
      { job_id: job.id },
      'scrape'
    );

    return reply.code(202).send({ job_id: job.id, job });
  });

  app.get('/api/v1/feed/status/:jobId', { preHandler: [requireAuth] }, async (request, reply) => {
    const { jobId } = request.params as { jobId: string };
    const res = await query(`SELECT * FROM jobs WHERE id = $1`, [jobId]);
    if (res.rowCount === 0) return reply.code(404).send({ error: 'Job not found' });
    return res.rows[0];
  });

  app.get('/api/v1/articles', { preHandler: [requireAuth] }, async (request) => {
    const qs = request.query as {
      status?: string;
      platform?: string;
      page?: string;
      limit?: string;
      source_id?: string;
    };
    const status = qs.status || 'pending';
    const page = Math.max(1, parseInt(qs.page || '1', 10) || 1);
    const limit = Math.min(100, Math.max(1, parseInt(qs.limit || '20', 10) || 20));
    const offset = (page - 1) * limit;

    const conditions: string[] = [];
    const params: unknown[] = [];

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

    const countRes = await query(
      `SELECT COUNT(*)::int AS total FROM raw_articles a JOIN sources s ON s.id = a.source_id ${where}`,
      params
    );
    params.push(limit, offset);

    const rowsRes = await query(
      `SELECT a.id, a.source_id, s.name AS source_name, s.platform AS source_platform,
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
       LIMIT $${params.length - 1} OFFSET $${params.length}`,
      params
    );

    return {
      items: rowsRes.rows,
      page,
      limit,
      total: countRes.rows[0].total,
    };
  });
}
