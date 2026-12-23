import 'dotenv/config';
import { z } from 'zod';
const envSchema = z.object({
    NODE_ENV: z.enum(['development', 'production', 'test']).default('development'),
    API_PORT: z.coerce.number().int().positive().default(3000),
    CORS_ORIGIN: z.string().default('*'),
    DATABASE_URL: z.string().default('postgresql://pk24:pk24_dev_password@localhost:5432/pk24_smm'),
    REDIS_URL: z.string().default('redis://localhost:6379/0'),
    JWT_ACCESS_SECRET: z.string().min(16).default('change-me-access-secret-min-32-chars'),
    JWT_REFRESH_SECRET: z.string().min(16).default('change-me-refresh-secret-min-32-chars'),
    JWT_ACCESS_EXPIRES_IN: z.string().default('7d'),
    JWT_REFRESH_EXPIRES_IN: z.string().default('30d'),
    ENCRYPTION_KEY: z
        .string()
        .regex(/^[0-9a-fA-F]{64}$/, 'ENCRYPTION_KEY must be a 64-character hex string (32 bytes)')
        .default('0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef'),
    ADMIN_NAME: z.string().default('PK24 Admin'),
    ADMIN_EMAIL: z.string().email().default('admin@pk24.local'),
    ADMIN_PASSWORD: z.string().min(8).default('ChangeMe123!'),
    S3_ENDPOINT: z.string().default('http://localhost:9000'),
    S3_PUBLIC_URL: z.string().default('http://localhost:9000/pk24-media'),
    S3_BUCKET: z.string().default('pk24-media'),
    S3_REGION: z.string().default('us-east-1'),
    S3_ACCESS_KEY: z.string().default('minioadmin'),
    S3_SECRET_KEY: z.string().default('minioadmin123'),
    S3_FORCE_PATH_STYLE: z
        .string()
        .default('true')
        .transform((v) => v === 'true'),
    CMS_API_URL: z.string().default('https://primekerala24x7.com'),
});
export const env = envSchema.parse(process.env);
//# sourceMappingURL=env.js.map