import crypto from 'node:crypto';
import { Redis } from 'ioredis';
import { env } from '../config/env.js';
export const redis = new Redis(env.REDIS_URL, {
    maxRetriesPerRequest: 3,
    lazyConnect: false,
});
/**
 * Publishes a Celery Protocol v2 task message directly to Redis.
 * Matches Python Celery's Kombu Redis transport format cleanly.
 */
export async function sendCeleryTask(taskName, kwargs, queue = 'ai', taskId = crypto.randomUUID()) {
    const args = [];
    const embed = { callbacks: null, errbacks: null, chain: null, chord: null };
    const bodyPayload = JSON.stringify([args, kwargs, embed]);
    const bodyBase64 = Buffer.from(bodyPayload, 'utf8').toString('base64');
    const envelope = {
        body: bodyBase64,
        'content-encoding': 'utf-8',
        'content-type': 'application/json',
        headers: {
            lang: 'js',
            task: taskName,
            id: taskId,
            root_id: taskId,
            parent_id: null,
            group: null,
            retries: 0,
            eta: null,
            expires: null,
            shadow: null,
            origin: 'pk24-node-api',
            argsrepr: JSON.stringify(args),
            kwargsrepr: JSON.stringify(kwargs),
        },
        properties: {
            correlation_id: taskId,
            reply_to: crypto.randomUUID(),
            delivery_mode: 2,
            delivery_info: {
                exchange: '',
                routing_key: queue,
            },
            priority: 0,
            body_encoding: 'base64',
            delivery_tag: crypto.randomUUID(),
        },
    };
    await redis.lpush(queue, JSON.stringify(envelope));
    return taskId;
}
//# sourceMappingURL=celeryPublisher.js.map