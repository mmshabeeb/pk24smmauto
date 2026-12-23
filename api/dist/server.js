import Fastify from 'fastify';
import cors from '@fastify/cors';
import multipart from '@fastify/multipart';
import { env } from './config/env.js';
import { pool } from './config/db.js';
import { redis } from './queue/celeryPublisher.js';
import { authRoutes } from './modules/auth/routes.js';
import { sourcesRoutes } from './modules/sources/routes.js';
import { feedRoutes } from './modules/feed/routes.js';
import { articlesRoutes } from './modules/articles/routes.js';
import { postsRoutes } from './modules/posts/routes.js';
import { settingsRoutes } from './modules/settings/routes.js';
import { cmsRoutes } from './modules/cms/routes.js';
const app = Fastify({
    logger: true,
    trustProxy: true,
});
await app.register(cors, {
    origin: env.CORS_ORIGIN === '*' ? true : env.CORS_ORIGIN.split(',').map((s) => s.trim()),
    credentials: true,
});
await app.register(multipart, {
    limits: {
        fileSize: 5 * 1024 * 1024, // 5 MB logo limit
    },
});
app.get('/health', async () => {
    await pool.query('SELECT 1');
    await redis.ping();
    return { status: 'ok', service: 'pk24-smm-api', time: new Date().toISOString() };
});
await app.register(authRoutes);
await app.register(sourcesRoutes);
await app.register(feedRoutes);
await app.register(articlesRoutes);
await app.register(postsRoutes);
await app.register(settingsRoutes);
await app.register(cmsRoutes);
const shutdown = async () => {
    await app.close();
    await pool.end();
    redis.disconnect();
    process.exit(0);
};
process.on('SIGTERM', shutdown);
process.on('SIGINT', shutdown);
app.listen({ port: env.API_PORT, host: '0.0.0.0' }).catch((err) => {
    app.log.error(err);
    process.exit(1);
});
//# sourceMappingURL=server.js.map