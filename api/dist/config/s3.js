import { S3Client, PutObjectCommand } from '@aws-sdk/client-s3';
import { env } from './env.js';
export const s3 = new S3Client({
    region: env.S3_REGION,
    endpoint: env.S3_ENDPOINT,
    forcePathStyle: env.S3_FORCE_PATH_STYLE,
    credentials: {
        accessKeyId: env.S3_ACCESS_KEY,
        secretAccessKey: env.S3_SECRET_KEY,
    },
});
export async function uploadMedia(key, body, contentType) {
    await s3.send(new PutObjectCommand({
        Bucket: env.S3_BUCKET,
        Key: key,
        Body: body,
        ContentType: contentType,
        CacheControl: 'public, max-age=31536000',
    }));
    return `${env.S3_PUBLIC_URL.replace(/\/+$/, '')}/${key}`;
}
//# sourceMappingURL=s3.js.map