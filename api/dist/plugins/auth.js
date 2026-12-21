import jwt from 'jsonwebtoken';
import { env } from '../config/env.js';
export function signAccessToken(user) {
    return jwt.sign({ sub: user.id, email: user.email, name: user.name, role: user.role }, env.JWT_ACCESS_SECRET, { expiresIn: env.JWT_ACCESS_EXPIRES_IN });
}
export function signRefreshToken(user) {
    return jwt.sign({ sub: user.id, type: 'refresh' }, env.JWT_REFRESH_SECRET, {
        expiresIn: env.JWT_REFRESH_EXPIRES_IN,
    });
}
export async function requireAuth(request, reply) {
    const authHeader = request.headers.authorization;
    if (!authHeader || !authHeader.startsWith('Bearer ')) {
        return reply.code(401).send({ error: 'Missing or invalid Authorization header' });
    }
    const token = authHeader.slice(7);
    try {
        const payload = jwt.verify(token, env.JWT_ACCESS_SECRET);
        request.user = {
            id: payload.sub,
            email: payload.email,
            name: payload.name,
            role: payload.role,
        };
    }
    catch {
        return reply.code(401).send({ error: 'Invalid or expired access token' });
    }
}
export async function requireAdmin(request, reply) {
    await requireAuth(request, reply);
    if (reply.sent)
        return;
    if (request.user?.role !== 'admin') {
        return reply.code(403).send({ error: 'Admin access required' });
    }
}
//# sourceMappingURL=auth.js.map