import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import { query } from '../../config/db.js';
import { requireAuth } from '../../plugins/auth.js';
import { sendCeleryTask } from '../../queue/celeryPublisher.js';

const approveBodySchema = z
  .object({
    ai_provider: z.enum(['mock', 'gemini', 'openai', 'anthropic']).optional(),
    image_provider: z.enum(['mock', 'gemini', 'openai']).optional(),
    template_id: z.string().uuid().optional(),
  })
  .optional();

export async function articlesRoutes(app: FastifyInstance) {
  app.post('/api/v1/articles/:id/approve', { preHandler: [requireAuth] }, async (request, reply) => {
    const { id } = request.params as { id: string };
    const parsed = approveBodySchema.safeParse(request.body);
    if (!parsed.success) {
      return reply.code(400).send({ error: 'Invalid payload', details: parsed.error.flatten() });
    }

    const articleRes = await query(
      `UPDATE raw_articles
       SET status = 'approved', reviewed_by = $2, reviewed_at = NOW()
       WHERE id = $1
       RETURNING id, title, status`,
      [id, request.user?.id ?? null]
    );
    if (articleRes.rowCount === 0) {
      return reply.code(404).send({ error: 'Article not found' });
    }

    const brandRes = await query(
      `SELECT default_rewrite_provider, default_image_provider, default_template_id
       FROM brand_settings WHERE key = 'default' LIMIT 1`
    );
    const brand = brandRes.rows[0] ?? {};

    const aiProvider = parsed.data?.ai_provider ?? brand.default_rewrite_provider ?? 'mock';
    const imageProvider = parsed.data?.image_provider ?? brand.default_image_provider ?? 'mock';
    const templateId = parsed.data?.template_id ?? brand.default_template_id ?? null;

    const postRes = await query(
      `INSERT INTO generated_posts (raw_article_id, ai_provider, image_provider, template_id, status)
       VALUES ($1, $2, $3, $4, 'rewriting')
       RETURNING id, raw_article_id, ai_provider, image_provider, template_id, status, created_at`,
      [id, aiProvider, imageProvider, templateId]
    );
    const post = postRes.rows[0];

    await sendCeleryTask(
      'app.tasks.rewriter.run_article_pipeline',
      { post_id: post.id, article_id: id },
      'ai'
    );

    return reply.code(202).send({ article: articleRes.rows[0], post });
  });

  app.post('/api/v1/articles/:id/reject', { preHandler: [requireAuth] }, async (request, reply) => {
    const { id } = request.params as { id: string };
    const res = await query(
      `UPDATE raw_articles
       SET status = 'rejected', reviewed_by = $2, reviewed_at = NOW()
       WHERE id = $1
       RETURNING id, title, status`,
      [id, request.user?.id ?? null]
    );
    if (res.rowCount === 0) return reply.code(404).send({ error: 'Article not found' });
    return { article: res.rows[0] };
  });
}
