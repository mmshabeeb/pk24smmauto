import bcrypt from 'bcryptjs';
import { env } from '../config/env.js';
import { pool } from '../config/db.js';
async function seed() {
    // 1. Seed default poster templates
    const portrait = await pool.query(`INSERT INTO poster_templates (name, aspect_ratio, html_template_key, width, height, is_default)
     VALUES ($1, '4:5', 'default_portrait', 1080, 1350, TRUE)
     ON CONFLICT (html_template_key) DO UPDATE SET name = EXCLUDED.name
     RETURNING id`, ['PK24 Portrait (4:5)']);
    await pool.query(`INSERT INTO poster_templates (name, aspect_ratio, html_template_key, width, height, is_default)
     VALUES ($1, '1:1', 'default_square', 1080, 1080, FALSE)
     ON CONFLICT (html_template_key) DO UPDATE SET name = EXCLUDED.name`, ['PK24 Square (1:1)']);
    // 2. Seed global brand settings
    await pool.query(`INSERT INTO brand_settings (key, brand_name, primary_color, accent_color, default_template_id)
     VALUES ('default', 'PK24 News', '#0B132B', '#E11D48', $1)
     ON CONFLICT (key) DO NOTHING`, [portrait.rows[0].id]);
    // 3. Seed admin account
    const hash = await bcrypt.hash(env.ADMIN_PASSWORD, 12);
    await pool.query(`INSERT INTO users (name, email, password_hash, role)
     VALUES ($1, $2, $3, 'admin')
     ON CONFLICT (email) DO NOTHING`, [env.ADMIN_NAME, env.ADMIN_EMAIL.toLowerCase(), hash]);
    // 4. Seed verified live Malayalam RSS news sources (idempotent)
    const sampleSources = [
        {
            group_name: 'Malayalam News',
            name: 'Reporter Live',
            platform: 'website',
            source_mode: 'rss',
            url: 'https://www.reporterlive.com/feed',
        },
        {
            group_name: 'Malayalam News',
            name: 'Asianet News',
            platform: 'website',
            source_mode: 'rss',
            url: 'https://www.asianetnews.com/rss',
        },
        {
            group_name: 'Malayalam News',
            name: 'OneIndia Malayalam',
            platform: 'website',
            source_mode: 'rss',
            url: 'https://malayalam.oneindia.com/rss/feeds/malayalam-news-fb.xml',
        },
        {
            group_name: 'Malayalam News',
            name: '24 News Malayalam',
            platform: 'website',
            source_mode: 'rss',
            url: 'https://www.twentyfournews.com/feed',
        },
    ];
    const existingSources = await pool.query('SELECT COUNT(*)::int AS cnt FROM sources');
    if (existingSources.rows[0].cnt === 0) {
        for (const s of sampleSources) {
            await pool.query(`INSERT INTO sources (group_name, name, platform, source_mode, url, is_active)
         VALUES ($1, $2, $3, $4, $5, TRUE)`, [s.group_name, s.name, s.platform, s.source_mode, s.url]);
        }
        console.log('[seed] Inserted verified Malayalam RSS news sources.');
    }
    console.log(`[seed] Completed. Admin user: ${env.ADMIN_EMAIL}`);
}
seed()
    .then(async () => {
    await pool.end();
    process.exit(0);
})
    .catch(async (err) => {
    console.error('[seed] Failed:', err);
    await pool.end();
    process.exit(1);
});
//# sourceMappingURL=seed.js.map