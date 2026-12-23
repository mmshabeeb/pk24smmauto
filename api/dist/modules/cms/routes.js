import { env } from '../../config/env.js';
import { requireAuth } from '../../plugins/auth.js';
function cmsUrl(path) {
    return `${env.CMS_API_URL.replace(/\/+$/, '')}${path}`;
}
async function proxyJson(path, init) {
    const res = await fetch(cmsUrl(path), {
        ...init,
        headers: {
            'Content-Type': 'application/json',
            'User-Agent': 'PK24-Studio-Control-Panel/1.0',
            ...(init?.headers ?? {}),
        },
    });
    const text = await res.text();
    let data = {};
    try {
        data = text ? JSON.parse(text) : {};
    }
    catch {
        data = { raw: text };
    }
    return { status: res.status, data };
}
export async function cmsRoutes(app) {
    // Single Studio login controls everything under /api/v1/cms/*
    app.addHook('preHandler', requireAuth);
    app.get('/api/v1/cms/health', async (_request, reply) => {
        try {
            const { status, data } = await proxyJson('/api/health');
            return reply.code(status).send({
                connected: status >= 200 && status < 300,
                cms_url: env.CMS_API_URL,
                upstream: data,
            });
        }
        catch (err) {
            return reply.code(502).send({
                connected: false,
                cms_url: env.CMS_API_URL,
                error: err instanceof Error ? err.message : 'CMS backend unreachable',
            });
        }
    });
    // --- News Articles ---
    app.get('/api/v1/cms/articles', async (_request, reply) => {
        try {
            const { status, data } = await proxyJson('/api/articles');
            const items = Array.isArray(data) ? data : [];
            return reply.code(status).send({ items, total: items.length });
        }
        catch (err) {
            return reply.code(502).send({ error: err instanceof Error ? err.message : 'Failed to load CMS articles' });
        }
    });
    app.post('/api/v1/cms/articles', async (request, reply) => {
        try {
            const { status, data } = await proxyJson('/api/articles', {
                method: 'POST',
                body: JSON.stringify(request.body ?? {}),
            });
            return reply.code(status).send(data);
        }
        catch (err) {
            return reply.code(502).send({ error: err instanceof Error ? err.message : 'Failed to save CMS article' });
        }
    });
    app.delete('/api/v1/cms/articles/:id', async (request, reply) => {
        try {
            const { id } = request.params;
            const { status, data } = await proxyJson(`/api/articles/${encodeURIComponent(id)}`, {
                method: 'DELETE',
            });
            return reply.code(status).send(data);
        }
        catch (err) {
            return reply.code(502).send({ error: err instanceof Error ? err.message : 'Failed to delete CMS article' });
        }
    });
    // --- Video Shorts ---
    app.get('/api/v1/cms/shorts', async (_request, reply) => {
        try {
            const { status, data } = await proxyJson('/api/shorts');
            const items = Array.isArray(data) ? data : [];
            return reply.code(status).send({ items, total: items.length });
        }
        catch (err) {
            return reply.code(502).send({ error: err instanceof Error ? err.message : 'Failed to load Video Shorts' });
        }
    });
    app.post('/api/v1/cms/shorts', async (request, reply) => {
        try {
            const { status, data } = await proxyJson('/api/shorts', {
                method: 'POST',
                body: JSON.stringify(request.body ?? {}),
            });
            return reply.code(status).send(data);
        }
        catch (err) {
            return reply.code(502).send({ error: err instanceof Error ? err.message : 'Failed to save Video Short' });
        }
    });
    app.delete('/api/v1/cms/shorts/:id', async (request, reply) => {
        try {
            const { id } = request.params;
            const { status, data } = await proxyJson(`/api/shorts/${encodeURIComponent(id)}`, {
                method: 'DELETE',
            });
            return reply.code(status).send(data);
        }
        catch (err) {
            return reply.code(502).send({ error: err instanceof Error ? err.message : 'Failed to delete Video Short' });
        }
    });
    // --- Markets & Gold ---
    app.get('/api/v1/cms/markets', async (_request, reply) => {
        try {
            const { status, data } = await proxyJson('/api/markets');
            return reply.code(status).send(data);
        }
        catch (err) {
            return reply.code(502).send({ error: err instanceof Error ? err.message : 'Failed to load market rates' });
        }
    });
    // --- AI News Reporter ---
    app.get('/api/v1/cms/ai-reporter/articles', async (_request, reply) => {
        try {
            const { status, data } = await proxyJson('/api/ai-reporter/articles');
            const items = Array.isArray(data) ? data : data?.items ?? [];
            return reply.code(status).send({ items, raw: data });
        }
        catch (err) {
            return reply.code(502).send({ error: err instanceof Error ? err.message : 'Failed to load AI Reporter articles' });
        }
    });
    app.post('/api/v1/cms/ai-reporter/ingest', async (request, reply) => {
        try {
            const { status, data } = await proxyJson('/api/ai-reporter/ingest', {
                method: 'POST',
                body: JSON.stringify(request.body ?? {}),
            });
            return reply.code(status).send(data);
        }
        catch (err) {
            return reply.code(502).send({ error: err instanceof Error ? err.message : 'Failed to trigger AI Reporter ingest' });
        }
    });
    // --- Media Upload Proxy ---
    app.post('/api/v1/cms/upload', async (request, reply) => {
        try {
            const { status, data } = await proxyJson('/api/upload', {
                method: 'POST',
                body: JSON.stringify(request.body ?? {}),
            });
            return reply.code(status).send(data);
        }
        catch (err) {
            return reply.code(502).send({ error: err instanceof Error ? err.message : 'Failed to upload media' });
        }
    });
}
//# sourceMappingURL=routes.js.map