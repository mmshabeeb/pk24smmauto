import bcrypt from 'bcryptjs';
import jwt from 'jsonwebtoken';
import { z } from 'zod';
import { query } from '../../config/db.js';
import { env } from '../../config/env.js';
import { requireAuth, signAccessToken, signRefreshToken } from '../../plugins/auth.js';
const loginSchema = z.object({
    email: z.string().email(),
    password: z.string().min(1),
});
const refreshSchema = z.object({
    refresh_token: z.string().min(1),
});
export async function authRoutes(app) {
    app.post('/api/v1/auth/login', async (request, reply) => {
        const parsed = loginSchema.safeParse(request.body);
        if (!parsed.success) {
            return reply.code(400).send({ error: 'Invalid credentials payload', details: parsed.error.flatten() });
        }
        const { email, password } = parsed.data;
        const res = await query(`SELECT id, name, email, password_hash, role, is_active FROM users WHERE email = $1`, [email.toLowerCase()]);
        const user = res.rows[0];
        if (!user || !user.is_active) {
            return reply.code(401).send({ error: 'Invalid email or password' });
        }
        const ok = await bcrypt.compare(password, user.password_hash);
        if (!ok) {
            return reply.code(401).send({ error: 'Invalid email or password' });
        }
        const authUser = { id: user.id, email: user.email, name: user.name, role: user.role };
        return {
            access_token: signAccessToken(authUser),
            refresh_token: signRefreshToken(authUser),
            user: authUser,
        };
    });
    app.post('/api/v1/auth/refresh', async (request, reply) => {
        const parsed = refreshSchema.safeParse(request.body);
        if (!parsed.success) {
            return reply.code(400).send({ error: 'Missing refresh_token' });
        }
        try {
            const payload = jwt.verify(parsed.data.refresh_token, env.JWT_REFRESH_SECRET);
            const res = await query(`SELECT id, name, email, role, is_active FROM users WHERE id = $1`, [payload.sub]);
            const user = res.rows[0];
            if (!user || !user.is_active) {
                return reply.code(401).send({ error: 'User not found or disabled' });
            }
            const authUser = { id: user.id, email: user.email, name: user.name, role: user.role };
            return {
                access_token: signAccessToken(authUser),
                refresh_token: signRefreshToken(authUser),
                user: authUser,
            };
        }
        catch {
            return reply.code(401).send({ error: 'Invalid or expired refresh token' });
        }
    });
    app.get('/api/v1/auth/me', { preHandler: [requireAuth] }, async (request) => {
        return { user: request.user };
    });
}
//# sourceMappingURL=routes.js.map