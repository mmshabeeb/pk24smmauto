import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import { execFile } from 'node:child_process';
import { promisify } from 'node:util';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { URL } from 'node:url';

const execFileAsync = promisify(execFile);
const __dirname = path.dirname(fileURLToPath(import.meta.url));
const POSTERS_DIR = path.join(__dirname, 'generated_posters');
fs.mkdirSync(POSTERS_DIR, { recursive: true });

const CHROME_PATH = [
  'C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe',
  'C:\\Program Files (x86)\\Microsoft\\Edge\\Application\\msedge.exe',
].find((p) => fs.existsSync(p));

const PORT = Number(process.env.API_PORT || 3000);
const BASE_URL = `http://localhost:${PORT}`;

let brand = {
  brand_name: 'Prime Kerala 24x7',
  logo_url: null,
  primary_color: '#0B132B',
  accent_color: '#E11D48',
  default_rewrite_provider: process.env.DEFAULT_REWRITE_PROVIDER || 'pollinations',
  default_image_provider: process.env.DEFAULT_IMAGE_PROVIDER || 'pollinations',
  default_template_id: 'tmpl-portrait',
  rewrite_system_prompt:
    'You are the chief digital editor for Prime Kerala 24x7 News. Rewrite the provided story in crisp, original Malayalam with zero reference or attribution to any original source or competitor media outlet. Never invent facts not present in the source.',
  few_shot_examples_json: [],
};

// Runtime API keys (loaded from env or set via Settings UI; NEVER returned raw in GET responses)
const apiKeys = {
  gemini: process.env.GEMINI_API_KEY || '',
  openai: process.env.OPENAI_API_KEY || '',
  anthropic: process.env.ANTHROPIC_API_KEY || '',
  groq: process.env.GROQ_API_KEY || '',
  openrouter: process.env.OPENROUTER_API_KEY || '',
};

// Verified live Malayalam RSS feeds
let sources = [
  {
    id: crypto.randomUUID(),
    group_name: 'Malayalam News',
    name: 'Reporter Live',
    platform: 'website',
    source_mode: 'rss',
    url: 'https://www.reporterlive.com/feed',
    is_active: true,
    last_fetched_at: null,
    last_error: null,
  },
  {
    id: crypto.randomUUID(),
    group_name: 'Malayalam News',
    name: 'Asianet News',
    platform: 'website',
    source_mode: 'rss',
    url: 'https://www.asianetnews.com/rss',
    is_active: true,
    last_fetched_at: null,
    last_error: null,
  },
  {
    id: crypto.randomUUID(),
    group_name: 'Malayalam News',
    name: 'OneIndia Malayalam',
    platform: 'website',
    source_mode: 'rss',
    url: 'https://malayalam.oneindia.com/rss/feeds/malayalam-news-fb.xml',
    is_active: true,
    last_fetched_at: null,
    last_error: null,
  },
  {
    id: crypto.randomUUID(),
    group_name: 'Malayalam News',
    name: '24 News Malayalam',
    platform: 'website',
    source_mode: 'rss',
    url: 'https://www.twentyfournews.com/feed',
    is_active: true,
    last_fetched_at: null,
    last_error: null,
  },
];

let articles = [];
const seenHashes = new Set();
let jobs = new Map();
let posts = [];
let publishLogs = [];

function decodeHtml(str = '') {
  return String(str)
    .replace(/<!\[CDATA\[([\s\S]*?)\]\]>/g, '$1')
    .replace(/&zwj;/gi, '\u200D')
    .replace(/&zwnj;/gi, '\u200C')
    .replace(/&nbsp;/gi, ' ')
    .replace(/&ndash;/gi, '–')
    .replace(/&mdash;/gi, '—')
    .replace(/&amp;/g, '&')
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>')
    .replace(/&quot;/g, '"')
    .replace(/&#39;|&apos;/g, "'")
    .replace(/&#(\d+);/g, (_, n) => String.fromCharCode(Number(n)))
    .replace(/&#x([0-9a-fA-F]+);/g, (_, h) => String.fromCharCode(parseInt(h, 16)));
}

function stripTags(html = '') {
  return decodeHtml(html)
    .replace(/<script[\s\S]*?<\/script>/gi, ' ')
    .replace(/<style[\s\S]*?<\/style>/gi, ' ')
    .replace(/<br\s*\/?>/gi, '\n')
    .replace(/<\/p>/gi, '\n\n')
    .replace(/<[^>]+>/g, ' ')
    .replace(/[ \t]+/g, ' ')
    .replace(/\n{3,}/g, '\n\n')
    .trim();
}

function getTag(block, tag) {
  const re = new RegExp(`<${tag}(?:\\s[^>]*)?>([\\s\\S]*?)<\\/${tag}>`, 'i');
  const m = block.match(re);
  return m ? decodeHtml(m[1]).trim() : '';
}

function extractImage(block) {
  const patterns = [
    /<media:content[^>]+url=["']([^"']+)["']/i,
    /<media:thumbnail[^>]+url=["']([^"']+)["']/i,
    /<enclosure[^>]+url=["']([^"']+)["']/i,
    /<img[^>]+src=["']([^"']+)["']/i,
  ];
  for (const re of patterns) {
    const m = block.match(re);
    if (m && m[1] && /^https?:\/\//i.test(m[1])) {
      return decodeHtml(m[1]);
    }
  }
  return null;
}

function parseRssItems(xml, source) {
  const itemMatches = xml.match(/<item[\s>][\s\S]*?<\/item>/gi) || [];
  const results = [];
  for (const block of itemMatches.slice(0, 12)) {
    const title = stripTags(getTag(block, 'title'));
    const link = stripTags(getTag(block, 'link'));
    if (!title || !link) continue;

    // Prefer content:encoded for full Malayalam article description, fall back to description
    const encoded = getTag(block, 'content:encoded');
    const desc = getTag(block, 'description');
    const bodyText = stripTags(encoded && encoded.length > desc.length ? encoded : desc);
    const rawImg = extractImage(block) || extractImage(encoded) || extractImage(desc);
    const pubRaw = getTag(block, 'pubDate');
    const pubDate = pubRaw ? new Date(pubRaw) : new Date();

    const hash = crypto.createHash('sha256').update(`${source.id}|${link.split('?')[0]}`).digest('hex');
    if (seenHashes.has(hash)) continue;
    seenHashes.add(hash);

    results.push({
      id: crypto.randomUUID(),
      source_id: source.id,
      source_name: source.name,
      source_platform: source.platform,
      title,
      body_text: bodyText || title,
      media_url: rawImg,
      stored_thumb_url: rawImg ? `${BASE_URL}/api/v1/image-proxy?url=${encodeURIComponent(rawImg)}` : null,
      source_url: link,
      published_at: Number.isNaN(pubDate.getTime()) ? new Date().toISOString() : pubDate.toISOString(),
      status: 'pending',
      fetched_at: new Date().toISOString(),
    });
  }
  return results;
}

async function fetchSourceFeed(source) {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), 10000);
  try {
    const resp = await fetch(source.url, {
      signal: controller.signal,
      headers: {
        'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) PK24-NewsBot/1.0',
        Accept: 'application/rss+xml, application/xml, text/xml, */*',
      },
    });
    if (!resp.ok) throw new Error(`HTTP ${resp.status}`);
    const xml = await resp.text();
    const items = parseRssItems(xml, source);
    source.last_fetched_at = new Date().toISOString();
    source.last_error = null;
    return items;
  } catch (err) {
    source.last_error = String(err.message || err);
    return [];
  } finally {
    clearTimeout(timer);
  }
}

async function refreshAll(job = null) {
  const active = sources.filter((s) => s.is_active);
  if (job) {
    job.total_items = active.length;
    job.processed_items = 0;
    job.failed_items = 0;
    job.status = 'running';
  }
  const collected = [];
  for (const src of active) {
    const items = await fetchSourceFeed(src);
    collected.push(...items);
    if (job) {
      job.processed_items += 1;
      if (src.last_error) job.failed_items += 1;
    }
  }
  if (collected.length > 0) {
    articles = [...collected, ...articles].sort(
      (a, b) => new Date(b.published_at).getTime() - new Date(a.published_at).getTime()
    );
  }
  if (job) {
    job.status = job.failed_items === active.length && active.length > 0 ? 'failed' : 'completed';
    job.inserted_articles = collected.length;
  }
  console.log(`[PK24 Live RSS] Fetched ${collected.length} new Malayalam articles from ${active.length} sources.`);
  return collected.length;
}

function escHtml(s = '') {
  return String(s)
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;');
}

const SOURCE_PATTERNS = [
  /\b(reporter\s*live|reporter\s*tv|asianet\s*news|oneindia(?:\s*malayalam)?|twentyfour\s*news|24\s*news(?:\s*malayalam)?|manorama(?:\s*online)?|mathrubhumi|mediaone|news18(?:\s*malayalam)?)\b/gi,
  /(റിപ്പോർട്ടർ\s*ടിവി|റിപ്പോർട്ടർ\s*ലൈവ്|ഏഷ്യാനെറ്റ്\s*ന്യൂസ്|ഏഷ്യാനെറ്റ്|വൺഇന്ത്യ(?:\s*മലയാളം)?|മനോരമ(?:\s*ഓൺലൈൻ)?|മാതൃഭൂമി|മീഡിയവൺ|ന്യൂസ്\s*18|24\s*ന്യൂസ്)/gi,
];

function stripSourceReferences(text = '') {
  let out = String(text || '');
  for (const re of SOURCE_PATTERNS) {
    out = out.replace(re, '');
  }
  // Remove leading wire/city dateline prefixes like "കൊച്ചി: " or "Kochi: "
  out = out.replace(/^[\u0D00-\u0D7FA-Za-z\s]{2,22}:\s*/u, '');
  return out.replace(/[ \t]{2,}/g, ' ').replace(/\n{3,}/g, '\n\n').trim();
}

function rewriteForPK24(article) {
  const cleanTitle = stripSourceReferences(article.title || '');
  const cleanBody = stripSourceReferences(article.body_text || cleanTitle);
  const sentences = cleanBody
    .split(/(?<=[.!?\n])\s+/)
    .map((s) => s.trim())
    .filter((s) => s.length > 8);

  const shortSub = (sentences[0] || cleanBody).slice(0, 145).trim();
  const bodyCopy = sentences.slice(0, 4).join(' ').trim() || cleanBody;

  const headline = cleanTitle.length > 96 ? cleanTitle.slice(0, 96).trim() : cleanTitle;
  const socialCaption = [
    `🔴 ${headline}`,
    '',
    bodyCopy,
    '',
    'കൂടുതൽ പ്രധാന വാർത്തകൾക്ക് Prime Kerala 24x7 ഫോളോ ചെയ്യുക.',
    '',
    '#PrimeKerala24x7 #PK24News #KeralaNews #MalayalamNews #BreakingNews',
  ].join('\n');

  const xText = `🔴 ${headline}\n\n${shortSub}\n\n#PrimeKerala24x7 #KeralaNews`.slice(0, 278);

  return {
    poster_headline: headline,
    poster_subheadline: shortSub,
    category_badge: 'പ്രധാന വാർത്ത',
    social_caption: socialCaption,
    x_post_text: xText,
    hashtags: ['#PrimeKerala24x7', '#PK24News', '#KeralaNews', '#MalayalamNews'],
  };
}

async function fetchImageAsDataUri(imageUrl) {
  if (!imageUrl || !/^https?:\/\//i.test(imageUrl)) return '';
  try {
    const resp = await fetch(imageUrl, { headers: { 'User-Agent': 'Mozilla/5.0' } });
    if (!resp.ok) return '';
    const ct = resp.headers.get('content-type') || 'image/jpeg';
    const buf = Buffer.from(await resp.arrayBuffer());
    return `data:${ct};base64,${buf.toString('base64')}`;
  } catch {
    return '';
  }
}

function extractJsonBlock(raw = '') {
  let text = String(raw || '').trim();
  if (text.startsWith('```')) {
    text = text.replace(/^```(?:json)?\s*/i, '').replace(/```\s*$/, '').trim();
  }
  return JSON.parse(text);
}

function buildRewritePrompt(article) {
  const examples = Array.isArray(brand.few_shot_examples_json) && brand.few_shot_examples_json.length > 0
    ? `\n\nStyle Examples from Prime Kerala 24x7:\n${JSON.stringify(brand.few_shot_examples_json, null, 2)}`
    : '';
  return (
    `${brand.rewrite_system_prompt}${examples}\n\n` +
    'Return STRICT JSON ONLY with keys:\n' +
    '- poster_headline (punchy Malayalam headline for poster, max 90 chars, NO original outlet name)\n' +
    '- poster_subheadline (1-line crisp Malayalam context, max 130 chars, NO original outlet name)\n' +
    '- category_badge (short Malayalam badge like "പ്രധാന വാർത്ത" or "കേരളം" or "ലോകം" or "സ്പോർട്സ്")\n' +
    '- social_caption (full rewritten Malayalam caption for Instagram/FB/Threads with hashtags, NO original outlet reference)\n' +
    '- x_post_text (concise Malayalam tweet max 270 chars)\n' +
    '- hashtags (array of hashtag strings)\n' +
    '- image_prompt (concise English prompt for a clean editorial news background with NO text, NO words, NO logos)\n\n' +
    `Original Headline: ${article.title}\nOriginal Body: ${String(article.body_text || '').slice(0, 3500)}`
  );
}

async function tryRewriteProvider(provider, article, prompt) {
  if (provider === 'gemini' && apiKeys.gemini) {
    const model = process.env.GEMINI_REWRITE_MODEL || 'gemini-3.5-flash-lite';
    const resp = await fetch(
      `https://generativelanguage.googleapis.com/v1beta/models/${model}:generateContent?key=${encodeURIComponent(apiKeys.gemini)}`,
      {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          contents: [{ parts: [{ text: prompt }] }],
          generationConfig: { responseMimeType: 'application/json', temperature: 0.4 },
        }),
      }
    );
    if (!resp.ok) throw new Error(`Gemini API HTTP ${resp.status}`);
    const data = await resp.json();
    const raw = data.candidates?.[0]?.content?.parts?.[0]?.text || '{}';
    return { ...extractJsonBlock(raw), _provider_used: `gemini (${model})` };
  }

  if (provider === 'openai' && apiKeys.openai) {
    const model = process.env.OPENAI_REWRITE_MODEL || 'gpt-4o-mini';
    const resp = await fetch('https://api.openai.com/v1/chat/completions', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${apiKeys.openai}` },
      body: JSON.stringify({
        model,
        response_format: { type: 'json_object' },
        messages: [
          { role: 'system', content: 'Return strict JSON only.' },
          { role: 'user', content: prompt },
        ],
      }),
    });
    if (!resp.ok) throw new Error(`OpenAI API HTTP ${resp.status}`);
    const data = await resp.json();
    return { ...extractJsonBlock(data.choices?.[0]?.message?.content || '{}'), _provider_used: `openai (${model})` };
  }

  if (provider === 'anthropic' && apiKeys.anthropic) {
    const model = process.env.ANTHROPIC_REWRITE_MODEL || 'claude-3-5-sonnet-latest';
    const resp = await fetch('https://api.anthropic.com/v1/messages', {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'x-api-key': apiKeys.anthropic,
        'anthropic-version': '2023-06-01',
      },
      body: JSON.stringify({
        model,
        max_tokens: 1200,
        system: 'Return strict JSON only. No markdown.',
        messages: [{ role: 'user', content: prompt }],
      }),
    });
    if (!resp.ok) throw new Error(`Anthropic API HTTP ${resp.status}`);
    const data = await resp.json();
    return { ...extractJsonBlock(data.content?.[0]?.text || '{}'), _provider_used: `anthropic (${model})` };
  }

  if (provider === 'groq' && apiKeys.groq) {
    const model = process.env.GROQ_MODEL || 'llama-3.3-70b-versatile';
    const resp = await fetch('https://api.groq.com/openai/v1/chat/completions', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${apiKeys.groq}` },
      body: JSON.stringify({
        model,
        response_format: { type: 'json_object' },
        messages: [
          { role: 'system', content: 'Return strict JSON only.' },
          { role: 'user', content: prompt },
        ],
      }),
    });
    if (!resp.ok) throw new Error(`Groq API HTTP ${resp.status}`);
    const data = await resp.json();
    return { ...extractJsonBlock(data.choices?.[0]?.message?.content || '{}'), _provider_used: `groq (${model})` };
  }

  if (provider === 'openrouter' && apiKeys.openrouter) {
    const model = process.env.OPENROUTER_MODEL || 'meta-llama/llama-3.3-70b-instruct:free';
    const resp = await fetch('https://openrouter.ai/api/v1/chat/completions', {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        Authorization: `Bearer ${apiKeys.openrouter}`,
        'HTTP-Referer': BASE_URL,
        'X-Title': 'PK24 SMM Auto',
      },
      body: JSON.stringify({
        model,
        messages: [
          { role: 'system', content: 'Return strict JSON only. No markdown.' },
          { role: 'user', content: prompt },
        ],
      }),
    });
    if (!resp.ok) throw new Error(`OpenRouter API HTTP ${resp.status}`);
    const data = await resp.json();
    return { ...extractJsonBlock(data.choices?.[0]?.message?.content || '{}'), _provider_used: `openrouter (${model})` };
  }

  if (provider === 'pollinations') {
    const resp = await fetch('https://text.pollinations.ai/', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        messages: [
          { role: 'system', content: 'You are a Malayalam news editor. Return strict JSON only, no markdown fences.' },
          { role: 'user', content: prompt },
        ],
        model: 'openai',
        jsonMode: true,
      }),
    });
    if (!resp.ok) throw new Error(`Pollinations Text HTTP ${resp.status}`);
    const parsed = extractJsonBlock(await resp.text());
    if (!parsed || !parsed.poster_headline) throw new Error('Pollinations returned incomplete JSON');
    return { ...parsed, _provider_used: 'pollinations (free/keyless)' };
  }

  throw new Error(`Provider '${provider}' is not configured (missing API key in Settings)`);
}

async function rewriteWithAI(article, requestedProvider = null) {
  const provider = String(requestedProvider || brand.default_rewrite_provider || 'auto_free').toLowerCase();
  const prompt = buildRewritePrompt(article);

  if (provider === 'mock') {
    return { ...rewriteForPK24(article), _provider_used: 'local-pk24-rules' };
  }

  // Smart Auto-Best Free API chain: Gemini (free key) -> Groq (free key) -> OpenRouter (:free) -> Pollinations (keyless) -> Local rules
  if (provider === 'auto_free') {
    const chain = ['gemini', 'groq', 'openrouter', 'pollinations'];
    for (const candidate of chain) {
      if (candidate !== 'pollinations' && !apiKeys[candidate]) continue;
      try {
        return await tryRewriteProvider(candidate, article, prompt);
      } catch (err) {
        console.warn(`[rewrite auto_free] ${candidate} failed: ${err.message}`);
      }
    }
    return { ...rewriteForPK24(article), _provider_used: 'local-pk24-rules (fallback)' };
  }

  // Explicit provider selected by user (free or paid)
  return await tryRewriteProvider(provider, article, prompt);
}

async function generateAiImageDataUri(promptText, isSquare = false, requestedProvider = null) {
  const provider = String(requestedProvider || brand.default_image_provider || 'auto_free').toLowerCase();
  const safePrompt = `${promptText}. Editorial photography style, cinematic lighting, clean lower third for typography. Strictly NO text, NO words, NO letters, NO logos, NO watermarks.`;

  const runSingle = async (p) => {
    if (p === 'pollinations') {
      const w = 1080;
      const h = isSquare ? 1080 : 1350;
      const seed = Math.floor(Math.random() * 999999);
      const url = `https://image.pollinations.ai/prompt/${encodeURIComponent(safePrompt)}?width=${w}&height=${h}&nologo=true&seed=${seed}`;
      const resp = await fetch(url, { headers: { 'User-Agent': 'Mozilla/5.0' } });
      if (!resp.ok) throw new Error(`Pollinations Image HTTP ${resp.status}`);
      const ct = resp.headers.get('content-type') || 'image/jpeg';
      const buf = Buffer.from(await resp.arrayBuffer());
      return { uri: `data:${ct};base64,${buf.toString('base64')}`, used: 'pollinations (free/keyless)' };
    }
    if (p === 'openai' && apiKeys.openai) {
      const model = process.env.OPENAI_IMAGE_MODEL || 'gpt-image-1';
      const resp = await fetch('https://api.openai.com/v1/images/generations', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${apiKeys.openai}` },
        body: JSON.stringify({ model, prompt: safePrompt, size: isSquare ? '1024x1024' : '1024x1536', n: 1 }),
      });
      if (!resp.ok) throw new Error(`OpenAI Image HTTP ${resp.status}`);
      const data = await resp.json();
      const b64 = data.data?.[0]?.b64_json;
      if (!b64) throw new Error('OpenAI image response missing b64_json');
      return { uri: `data:image/png;base64,${b64}`, used: `openai (${model})` };
    }
    if (p === 'gemini' && apiKeys.gemini) {
      const model = process.env.GEMINI_IMAGE_MODEL || 'imagen-3.0-generate-002';
      const resp = await fetch(
        `https://generativelanguage.googleapis.com/v1beta/models/${model}:predict?key=${encodeURIComponent(apiKeys.gemini)}`,
        {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({
            instances: [{ prompt: safePrompt }],
            parameters: { sampleCount: 1, aspectRatio: isSquare ? '1:1' : '3:4' },
          }),
        }
      );
      if (!resp.ok) throw new Error(`Gemini Imagen HTTP ${resp.status}`);
      const data = await resp.json();
      const b64 = data.predictions?.[0]?.bytesBase64Encoded;
      if (!b64) throw new Error('Gemini Imagen response missing image bytes');
      return { uri: `data:image/png;base64,${b64}`, used: `gemini (${model})` };
    }
    throw new Error(`Image provider '${p}' is not configured (missing API key in Settings)`);
  };

  if (provider === 'auto_free') {
    for (const candidate of ['gemini', 'pollinations']) {
      if (candidate !== 'pollinations' && !apiKeys[candidate]) continue;
      try {
        return await runSingle(candidate);
      } catch (err) {
        console.warn(`[image auto_free] ${candidate} failed: ${err.message}`);
      }
    }
    return { uri: '', used: 'original-photo (fallback)' };
  }

  return await runSingle(provider);
}

function sanitizeGeneratedHtml(raw = '') {
  let html = String(raw || '').trim();
  if (html.startsWith('```')) {
    html = html.replace(/^```(?:html)?\s*/i, '').replace(/```\s*$/, '').trim();
  }
  const idx = html.toLowerCase().indexOf('<!doctype html');
  if (idx > 0) html = html.slice(idx);
  const htmlIdx = html.toLowerCase().indexOf('<html');
  if (idx === -1 && htmlIdx > 0) html = `<!DOCTYPE html>\n${html.slice(htmlIdx)}`;
  return html;
}

function parseDataUri(dataUri = '') {
  const m = String(dataUri || '').match(/^data:([^;]+);base64,(.+)$/s);
  if (!m) return null;
  return { mediaType: m[1], base64: m[2] };
}

async function generateCustomPosterHtml({ mode, post, dataUri, width, height }) {
  const headline = String(post.poster_headline || '');
  const subheadline = String(post.poster_subheadline || '');
  const badge = String(post.category_badge || 'പ്രധാന വാർത്ത');
  const brandName = brand.brand_name || 'Prime Kerala 24x7';
  const primary = brand.primary_color || '#0B132B';
  const accent = brand.accent_color || '#E11D48';
  const parsedImg = parseDataUri(dataUri);

  const presetRules =
    mode === 'claude_preset'
      ? `STRICTLY MAINTAIN the Prime Kerala 24x7 preset template structure:
- Top-left pill logo: "PRIME KERALA" on dark navy (${primary}) + "24x7" on crimson (${accent})
- Top-right category badge (${accent}): "${badge}"
- Full-bleed hero image using src="{{HERO_IMG}}" (adjust object-position so any faces/subjects are NOT cropped or covered by text!)
- Smooth dark gradient scrim at the bottom whose opacity & height adapt to the image brightness
- Crimson accent rule bar above headline
- Large bold white Malayalam headline + light subheadline at the bottom
- Clean bottom footer: "PRIME KERALA 24x7 NEWS" on left, "primekerala24x7" on right
- NEVER add any original source/competitor media outlet name.`
      : `Create a FRESH, MODERN, agency-quality editorial news poster layout for ${brandName} tailored specifically to the mood and story below:
- You may design a creative split-screen, magazine cover, angled overlay, bold framed card, or high-impact breaking layout
- Must include the hero image using src="{{HERO_IMG}}" (respect faces/focal area!)
- Must include the brand identity "PRIME KERALA 24x7" and category badge "${badge}"
- Must include a clean footer with "primekerala24x7"
- NEVER add any original source/competitor media outlet name.`;

  const promptText =
    `You are an expert art director designing a ${width}x${height}px social media news poster in pure self-contained HTML + CSS.\n` +
    `${presetRules}\n\n` +
    `EXACT COPY TO RENDER (do NOT alter the Malayalam text):\n` +
    `Headline: ${headline}\n` +
    `Subheadline: ${subheadline}\n` +
    `Badge: ${badge}\n\n` +
    `TECHNICAL RULES:\n` +
    `- Root html, body MUST be exactly width: ${width}px; height: ${height}px; overflow: hidden; margin: 0; padding: 0;\n` +
    `- font-family: "Nirmala UI", "Noto Sans Malayalam", "Segoe UI", sans-serif;\n` +
    `- Use ONLY {{HERO_IMG}} as the img src attribute (never invent external URLs!).\n` +
    `- NO JavaScript, NO external fonts or links.\n` +
    `- Return ONLY the complete raw HTML document starting with <!DOCTYPE html>.`;

  // 1. Prefer Anthropic Claude (with Vision so Claude sees the actual image!)
  if (apiKeys.anthropic) {
    const model = process.env.ANTHROPIC_REWRITE_MODEL || 'claude-3-5-sonnet-latest';
    const contentBlocks = [];
    if (parsedImg && ['image/jpeg', 'image/png', 'image/webp', 'image/gif'].includes(parsedImg.mediaType)) {
      contentBlocks.push({
        type: 'image',
        source: { type: 'base64', media_type: parsedImg.mediaType, data: parsedImg.base64 },
      });
    }
    contentBlocks.push({ type: 'text', text: promptText });

    const resp = await fetch('https://api.anthropic.com/v1/messages', {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'x-api-key': apiKeys.anthropic,
        'anthropic-version': '2023-06-01',
      },
      body: JSON.stringify({
        model,
        max_tokens: 3500,
        messages: [{ role: 'user', content: contentBlocks }],
      }),
    });
    if (!resp.ok) throw new Error(`Claude Design API HTTP ${resp.status}`);
    const data = await resp.json();
    const html = sanitizeGeneratedHtml(data.content?.[0]?.text || '');
    if (html.includes('<html')) {
      return {
        html: html.replaceAll('{{HERO_IMG}}', dataUri || ''),
        designUsed: `${mode === 'claude_preset' ? 'claude-preset' : 'claude-fresh'} (${model})`,
      };
    }
  }

  // 2. For ai_fresh (or fallback), try Gemini (with Vision!) then Pollinations keyless
  if (mode === 'ai_fresh') {
    if (apiKeys.gemini) {
      const model = process.env.GEMINI_REWRITE_MODEL || 'gemini-3.5-flash-lite';
      const parts = [];
      if (parsedImg) {
        parts.push({ inline_data: { mime_type: parsedImg.mediaType, data: parsedImg.base64 } });
      }
      parts.push({ text: promptText });
      const resp = await fetch(
        `https://generativelanguage.googleapis.com/v1beta/models/${model}:generateContent?key=${encodeURIComponent(apiKeys.gemini)}`,
        {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({ contents: [{ parts }], generationConfig: { temperature: 0.7 } }),
        }
      );
      if (resp.ok) {
        const data = await resp.json();
        const html = sanitizeGeneratedHtml(data.candidates?.[0]?.content?.parts?.[0]?.text || '');
        if (html.includes('<html')) {
          return { html: html.replaceAll('{{HERO_IMG}}', dataUri || ''), designUsed: `gemini-fresh (${model})` };
        }
      }
    }

    // Free keyless creative fallback via Pollinations
    try {
      const resp = await fetch('https://text.pollinations.ai/', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          model: 'openai',
          messages: [
            { role: 'system', content: 'Return ONLY a complete self-contained HTML5 document starting with <!DOCTYPE html>. No markdown fences.' },
            { role: 'user', content: promptText },
          ],
        }),
      });
      if (resp.ok) {
        const html = sanitizeGeneratedHtml(await resp.text());
        if (html.includes('<html')) {
          return { html: html.replaceAll('{{HERO_IMG}}', dataUri || ''), designUsed: 'pollinations-fresh (free)' };
        }
      }
    } catch (err) {
      console.warn('[ai_fresh pollinations] fallback to preset:', err.message);
    }
  }

  return null; // Caller falls back cleanly to deterministic preset template
}

async function renderPosterPng(post, originalImageUrl, overrideDataUri = '', designMode = 'preset') {
  if (!CHROME_PATH) {
    throw new Error('Chrome/Edge not found for Malayalam HTML-to-PNG poster rendering');
  }
  const isSquare = brand.default_template_id === 'tmpl-square';
  const width = 1080;
  const height = isSquare ? 1080 : 1350;
  const dataUri = overrideDataUri || (await fetchImageAsDataUri(originalImageUrl));
  const headline = String(post.poster_headline || '');
  const subheadline = String(post.poster_subheadline || '');
  const badge = String(post.category_badge || 'പ്രധാന വാർത്ത');
  const hLen = headline.length;
  const hSize = hLen > 80 ? 48 : hLen > 52 ? 56 : 64;

  let html = '';
  let designUsed = 'pk24-preset';

  if (designMode === 'claude_preset' || designMode === 'ai_fresh') {
    const custom = await generateCustomPosterHtml({ mode: designMode, post, dataUri, width, height });
    if (custom) {
      html = custom.html;
      designUsed = custom.designUsed;
    } else {
      designUsed = designMode === 'claude_preset'
        ? 'pk24-preset (add Anthropic key in Settings for Claude Vision)'
        : 'pk24-preset (AI fresh fallback)';
    }
  }

  if (!html) html = `<!DOCTYPE html>
<html lang="ml">
<head>
<meta charset="UTF-8" />
<style>
  * { box-sizing: border-box; margin: 0; padding: 0; }
  html, body {
    width: ${width}px;
    height: ${height}px;
    overflow: hidden;
    background: #0B132B;
    font-family: "Nirmala UI", "Noto Sans Malayalam", "Segoe UI", sans-serif;
  }
  .canvas {
    position: relative;
    width: ${width}px;
    height: ${height}px;
    overflow: hidden;
    background: linear-gradient(160deg, #0B132B 0%, #1E293B 55%, #4C0519 100%);
  }
  .hero-img {
    position: absolute;
    inset: 0;
    width: ${width}px;
    height: ${isSquare ? 1080 : 1080}px;
    object-fit: cover;
    object-position: center top;
  }
  .scrim {
    position: absolute;
    inset: 0;
    background: linear-gradient(
      180deg,
      rgba(11, 19, 43, 0.55) 0%,
      rgba(11, 19, 43, 0.08) 26%,
      rgba(11, 19, 43, 0.35) 48%,
      rgba(11, 19, 43, 0.94) 68%,
      rgba(7, 11, 24, 1.0) 100%
    );
  }
  .top-bar {
    position: absolute;
    top: 44px;
    left: 48px;
    right: 48px;
    display: flex;
    justify-content: space-between;
    align-items: center;
  }
  .brand-pill {
    display: inline-flex;
    align-items: center;
    background: rgba(9, 15, 29, 0.88);
    border: 2px solid rgba(255, 255, 255, 0.28);
    border-radius: 12px;
    overflow: hidden;
    box-shadow: 0 8px 24px rgba(0,0,0,0.45);
  }
  .brand-left {
    padding: 12px 18px;
    color: #FFFFFF;
    font-size: 26px;
    font-weight: 900;
    letter-spacing: 0.8px;
  }
  .brand-right {
    background: #E11D48;
    padding: 12px 16px;
    color: #FFFFFF;
    font-size: 26px;
    font-weight: 900;
  }
  .cat-badge {
    background: #E11D48;
    color: #FFFFFF;
    font-size: 24px;
    font-weight: 800;
    padding: 10px 22px;
    border-radius: 8px;
    box-shadow: 0 6px 20px rgba(225, 29, 72, 0.45);
  }
  .content {
    position: absolute;
    left: 54px;
    right: 54px;
    bottom: 54px;
  }
  .accent-bar {
    width: 110px;
    height: 9px;
    background: linear-gradient(90deg, #E11D48, #FB7185);
    border-radius: 5px;
    margin-bottom: 24px;
  }
  .headline {
    color: #FFFFFF;
    font-size: ${hSize}px;
    font-weight: 800;
    line-height: 1.38;
    margin-bottom: 22px;
    text-shadow: 0 4px 18px rgba(0, 0, 0, 0.7);
  }
  .subheadline {
    color: rgba(241, 245, 249, 0.90);
    font-size: 28px;
    font-weight: 500;
    line-height: 1.5;
    margin-bottom: 30px;
  }
  .footer {
    display: flex;
    justify-content: space-between;
    align-items: center;
    border-top: 2px solid rgba(255, 255, 255, 0.22);
    padding-top: 20px;
    color: rgba(226, 232, 240, 0.85);
    font-size: 22px;
    font-weight: 700;
    letter-spacing: 0.6px;
  }
  .footer-accent {
    color: #FB7185;
  }
</style>
</head>
<body>
  <div class="canvas">
    ${dataUri ? `<img class="hero-img" src="${dataUri}" />` : ''}
    <div class="scrim"></div>
    <div class="top-bar">
      <div class="brand-pill">
        <span class="brand-left">PRIME KERALA</span>
        <span class="brand-right">24x7</span>
      </div>
      <div class="cat-badge">${escHtml(badge)}</div>
    </div>
    <div class="content">
      <div class="accent-bar"></div>
      <h1 class="headline">${escHtml(headline)}</h1>
      ${subheadline ? `<p class="subheadline">${escHtml(subheadline)}</p>` : ''}
      <div class="footer">
        <span>PRIME KERALA <span class="footer-accent">24x7 NEWS</span></span>
        <span>primekerala24x7</span>
      </div>
    </div>
  </div>
</body>
</html>`;

  const fileStem = `${post.id}-v${post.version}-${Date.now()}`;
  const htmlPath = path.join(POSTERS_DIR, `${fileStem}.html`);
  const pngPath = path.join(POSTERS_DIR, `${fileStem}.png`);
  fs.writeFileSync(htmlPath, html, 'utf8');

  try {
    await execFileAsync(CHROME_PATH, [
      '--headless=new',
      '--disable-gpu',
      '--no-sandbox',
      '--hide-scrollbars',
      `--window-size=${width},${height}`,
      `--screenshot=${pngPath}`,
      pathToFileURL(htmlPath).href,
    ], { timeout: 25000 });
  } finally {
    try { fs.unlinkSync(htmlPath); } catch {}
  }

  return { url: `${BASE_URL}/generated-posters/${fileStem}.png`, designUsed };
}

function sendJson(res, status, data) {
  res.writeHead(status, {
    'Content-Type': 'application/json',
    'Access-Control-Allow-Origin': '*',
    'Access-Control-Allow-Headers': 'Content-Type, Authorization',
    'Access-Control-Allow-Methods': 'GET, POST, PATCH, PUT, DELETE, OPTIONS',
  });
  res.end(JSON.stringify(data));
}

function readBody(req) {
  return new Promise((resolve) => {
    let raw = '';
    req.on('data', (chunk) => (raw += chunk));
    req.on('end', () => {
      try {
        resolve(raw ? JSON.parse(raw) : {});
      } catch {
        resolve({});
      }
    });
  });
}

const server = http.createServer(async (req, res) => {
  if (req.method === 'OPTIONS') {
    res.writeHead(204, {
      'Access-Control-Allow-Origin': '*',
      'Access-Control-Allow-Headers': 'Content-Type, Authorization',
      'Access-Control-Allow-Methods': 'GET, POST, PATCH, PUT, DELETE, OPTIONS',
    });
    return res.end();
  }

  const u = new URL(req.url || '/', BASE_URL);
  const p = u.pathname;
  const m = req.method || 'GET';

  if (p === '/health') return sendJson(res, 200, { status: 'ok', mode: 'live-malayalam-rss', article_count: articles.length });

  if (m === 'GET' && p.startsWith('/generated-posters/')) {
    const safeName = path.basename(p);
    const fullPath = path.join(POSTERS_DIR, safeName);
    if (!fs.existsSync(fullPath)) return sendJson(res, 404, { error: 'Poster file not found' });
    const buf = fs.readFileSync(fullPath);
    res.writeHead(200, {
      'Content-Type': 'image/png',
      'Access-Control-Allow-Origin': '*',
      'Cache-Control': 'no-cache',
    });
    return res.end(buf);
  }

  // CORS-safe image proxy so Flutter Web CanvasKit renders real news images
  if (m === 'GET' && p === '/api/v1/image-proxy') {
    const target = u.searchParams.get('url');
    if (!target || !/^https?:\/\//i.test(target)) {
      return sendJson(res, 400, { error: 'Invalid image URL' });
    }
    try {
      const upstream = await fetch(target, {
        headers: { 'User-Agent': 'Mozilla/5.0' },
      });
      if (!upstream.ok) {
        return sendJson(res, 502, { error: `Upstream HTTP ${upstream.status}` });
      }
      const ct = upstream.headers.get('content-type') || 'image/jpeg';
      const buf = Buffer.from(await upstream.arrayBuffer());
      res.writeHead(200, {
        'Content-Type': ct,
        'Access-Control-Allow-Origin': '*',
        'Cache-Control': 'public, max-age=3600',
      });
      return res.end(buf);
    } catch (err) {
      return sendJson(res, 502, { error: String(err.message || err) });
    }
  }

  // Auth
  if (m === 'POST' && p === '/api/v1/auth/login') {
    const body = await readBody(req);
    const email = String(body.email || 'admin@pk24.local').toLowerCase();
    return sendJson(res, 200, {
      access_token: 'local-demo-token',
      refresh_token: 'local-demo-refresh',
      user: { id: 'local-admin-1', name: 'PK24 Admin', email, role: 'admin' },
    });
  }
  if (m === 'GET' && p === '/api/v1/auth/me') {
    return sendJson(res, 200, { user: { id: 'local-admin-1', name: 'PK24 Admin', email: 'admin@pk24.local', role: 'admin' } });
  }

  // Sources
  if (m === 'GET' && p === '/api/v1/sources') return sendJson(res, 200, { items: sources });
  if (m === 'POST' && p === '/api/v1/sources') {
    const body = await readBody(req);
    const src = {
      id: crypto.randomUUID(),
      group_name: body.group_name || 'Malayalam News',
      name: body.name || 'New Source',
      platform: body.platform || 'website',
      source_mode: body.source_mode || 'rss',
      url: body.url || 'https://www.reporterlive.com/feed',
      is_active: true,
      last_fetched_at: null,
      last_error: null,
    };
    sources.push(src);
    return sendJson(res, 201, src);
  }
  const srcMatch = p.match(/^\/api\/v1\/sources\/([^/]+)$/);
  if (srcMatch && m === 'PATCH') {
    const body = await readBody(req);
    const s = sources.find((x) => x.id === srcMatch[1]);
    if (!s) return sendJson(res, 404, { error: 'Source not found' });
    Object.assign(s, body);
    return sendJson(res, 200, s);
  }
  if (srcMatch && m === 'DELETE') {
    sources = sources.filter((x) => x.id !== srcMatch[1]);
    return sendJson(res, 200, { deleted: true });
  }

  // Feed refresh
  if (m === 'POST' && p === '/api/v1/feed/refresh') {
    const jobId = crypto.randomUUID();
    const job = { id: jobId, job_type: 'feed_refresh', status: 'running', total_items: sources.length, processed_items: 0, failed_items: 0 };
    jobs.set(jobId, job);
    refreshAll(job).catch((err) => {
      job.status = 'failed';
      job.error_message = String(err);
    });
    return sendJson(res, 202, { job_id: jobId, job });
  }
  const jobMatch = p.match(/^\/api\/v1\/feed\/status\/([^/]+)$/);
  if (jobMatch && m === 'GET') {
    const job = jobs.get(jobMatch[1]);
    if (!job) return sendJson(res, 404, { error: 'Job not found' });
    return sendJson(res, 200, job);
  }

  // Articles
  if (m === 'GET' && p === '/api/v1/articles') {
    const status = u.searchParams.get('status') || 'pending';
    const platform = u.searchParams.get('platform');
    const byStatus = status === 'all' ? articles : articles.filter((a) => a.status === status);
    const counts = {
      website: byStatus.filter((a) => a.source_platform === 'website').length,
      instagram: byStatus.filter((a) => a.source_platform === 'instagram').length,
      facebook: byStatus.filter((a) => a.source_platform === 'facebook').length,
    };
    const items = platform && ['website', 'instagram', 'facebook'].includes(platform)
      ? byStatus.filter((a) => a.source_platform === platform)
      : byStatus;
    return sendJson(res, 200, { items, counts, page: 1, limit: 100, total: items.length });
  }
  const approveMatch = p.match(/^\/api\/v1\/articles\/([^/]+)\/approve$/);
  if (approveMatch && m === 'POST') {
    const art = articles.find((a) => a.id === approveMatch[1]);
    if (!art) return sendJson(res, 404, { error: 'Article not found' });
    art.status = 'approved';
    const id = crypto.randomUUID();
    const post = {
      id,
      raw_article_id: art.id,
      original_title: art.title,
      source_name: art.source_name,
      ai_provider: brand.default_rewrite_provider,
      image_provider: brand.default_image_provider,
      category_badge: 'വാർത്ത',
      poster_headline: art.title,
      poster_subheadline: art.body_text.slice(0, 140),
      social_caption: `${art.title}\n\n${art.body_text}\n\nകൂടുതൽ വാർത്തകൾക്കായി ${brand.brand_name} ഫോളോ ചെയ്യൂ.`,
      x_post_text: `${art.title} #PK24News #MalayalamNews`.slice(0, 275),
      hashtags: ['#PK24News', '#MalayalamNews', '#KeralaNews'],
      image_prompt: `Editorial news background symbolizing: ${art.title}. Clean frame, no text, no logos.`,
      final_poster_url: art.stored_thumb_url,
      version: 1,
      status: 'ready',
      updated_at: new Date().toISOString(),
    };
    posts.unshift(post);
    return sendJson(res, 202, { article: art, post });
  }
  const rejectMatch = p.match(/^\/api\/v1\/articles\/([^/]+)\/reject$/);
  if (rejectMatch && m === 'POST') {
    const art = articles.find((a) => a.id === rejectMatch[1]);
    if (!art) return sendJson(res, 404, { error: 'Article not found' });
    art.status = 'rejected';
    return sendJson(res, 200, { article: art });
  }

  // Posts
  if (m === 'GET' && p === '/api/v1/posts') return sendJson(res, 200, { items: posts });
  const postMatch = p.match(/^\/api\/v1\/posts\/([^/]+)$/);
  if (postMatch && m === 'GET') {
    const post = posts.find((x) => x.id === postMatch[1]);
    if (!post) return sendJson(res, 404, { error: 'Post not found' });
    return sendJson(res, 200, post);
  }
  if (postMatch && m === 'PATCH') {
    const body = await readBody(req);
    const post = posts.find((x) => x.id === postMatch[1]);
    if (!post) return sendJson(res, 404, { error: 'Post not found' });
    Object.assign(post, body, { updated_at: new Date().toISOString() });
    return sendJson(res, 200, post);
  }
  const rewriteMatch = p.match(/^\/api\/v1\/posts\/([^/]+)\/rewrite$/);
  if (rewriteMatch && m === 'POST') {
    const body = await readBody(req);
    const post = posts.find((x) => x.id === rewriteMatch[1]);
    if (!post) return sendJson(res, 404, { error: 'Post not found' });
    const art = articles.find((a) => a.id === post.raw_article_id) || {
      title: post.original_title || post.poster_headline,
      body_text: post.social_caption || post.poster_subheadline,
    };
    try {
      const requestedProvider = body.ai_provider || 'auto_free';
      const rewritten = await rewriteWithAI(art, requestedProvider);
      const used = rewritten._provider_used || 'auto_free';
      delete rewritten._provider_used;
      Object.assign(post, rewritten, {
        ai_provider: used,
        version: post.version + 1,
        status: 'ready',
        updated_at: new Date().toISOString(),
      });
      return sendJson(res, 200, post);
    } catch (err) {
      return sendJson(res, 502, { error: `AI rewrite failed: ${err.message || err}` });
    }
  }
  const regenMatch = p.match(/^\/api\/v1\/posts\/([^/]+)\/regenerate$/);
  if (regenMatch && m === 'POST') {
    const body = await readBody(req);
    const post = posts.find((x) => x.id === regenMatch[1]);
    if (!post) return sendJson(res, 404, { error: 'Post not found' });
    if (body.poster_headline) post.poster_headline = String(body.poster_headline);
    if (body.poster_subheadline !== undefined) post.poster_subheadline = String(body.poster_subheadline);
    if (body.category_badge) post.category_badge = String(body.category_badge);
    if (body.social_caption) post.social_caption = String(body.social_caption);
    if (body.x_post_text) post.x_post_text = String(body.x_post_text);
    post.version += 1;
    const art = articles.find((a) => a.id === post.raw_article_id);
    const origImg = art?.media_url || '';
    const imageMode = String(body.image_source || 'original');
    const designMode = String(body.design_mode || 'preset');
    const isSquare = brand.default_template_id === 'tmpl-square';
    try {
      let overrideUri = '';
      let imageUsed = 'original-news-photo';
      if (imageMode !== 'original') {
        const prompt = post.image_prompt || `Editorial news background representing: ${post.poster_headline}`;
        const result = await generateAiImageDataUri(prompt, isSquare, imageMode);
        overrideUri = result.uri || '';
        imageUsed = result.used || imageMode;
      }
      const rendered = await renderPosterPng(post, origImg, overrideUri, designMode);
      post.final_poster_url = rendered.url;
      post.image_provider = imageUsed;
      post.design_mode = rendered.designUsed;
      post.status = 'ready';
      post.updated_at = new Date().toISOString();
      return sendJson(res, 200, post);
    } catch (err) {
      return sendJson(res, 500, { error: `Poster render failed: ${err.message || err}` });
    }
  }
  const pubMatch = p.match(/^\/api\/v1\/posts\/([^/]+)\/publish$/);
  if (pubMatch && m === 'POST') {
    const body = await readBody(req);
    const post = posts.find((x) => x.id === pubMatch[1]);
    if (!post) return sendJson(res, 404, { error: 'Post not found' });
    const platforms = Array.isArray(body.platforms) ? body.platforms : ['instagram', 'facebook', 'x', 'threads'];
    const created = platforms.map((platform) => {
      const log = {
        id: crypto.randomUUID(),
        generated_post_id: post.id,
        platform,
        remote_post_id: `dryrun-${platform}-${crypto.randomBytes(3).toString('hex')}`,
        remote_url: `https://dryrun.local/${platform}/${post.id.slice(0, 8)}`,
        status: 'published',
        attempts: 1,
        published_at: new Date().toISOString(),
      };
      publishLogs.unshift(log);
      return log;
    });
    post.status = 'published';
    return sendJson(res, 202, { post_id: post.id, logs: created });
  }
  const pubStatusMatch = p.match(/^\/api\/v1\/posts\/([^/]+)\/publish-status$/);
  if (pubStatusMatch && m === 'GET') {
    return sendJson(res, 200, { items: publishLogs.filter((l) => l.generated_post_id === pubStatusMatch[1]) });
  }

  // Settings
  if (m === 'GET' && p === '/api/v1/settings/brand') {
    return sendJson(res, 200, {
      brand: {
        ...brand,
        has_gemini_key: Boolean(apiKeys.gemini),
        has_openai_key: Boolean(apiKeys.openai),
        has_anthropic_key: Boolean(apiKeys.anthropic),
        has_groq_key: Boolean(apiKeys.groq),
        has_openrouter_key: Boolean(apiKeys.openrouter),
      },
      templates: [
        { id: 'tmpl-portrait', name: 'PK24 Portrait (4:5)', aspect_ratio: '4:5', is_default: true },
        { id: 'tmpl-square', name: 'PK24 Square (1:1)', aspect_ratio: '1:1', is_default: false },
      ],
    });
  }
  if (m === 'PUT' && p === '/api/v1/settings/brand') {
    const body = await readBody(req);
    if (body.gemini_api_key) apiKeys.gemini = String(body.gemini_api_key).trim();
    if (body.openai_api_key) apiKeys.openai = String(body.openai_api_key).trim();
    if (body.anthropic_api_key) apiKeys.anthropic = String(body.anthropic_api_key).trim();
    if (body.groq_api_key) apiKeys.groq = String(body.groq_api_key).trim();
    if (body.openrouter_api_key) apiKeys.openrouter = String(body.openrouter_api_key).trim();
    const {
      gemini_api_key,
      openai_api_key,
      anthropic_api_key,
      groq_api_key,
      openrouter_api_key,
      ...brandUpdates
    } = body;
    Object.assign(brand, brandUpdates);
    return sendJson(res, 200, {
      brand: {
        ...brand,
        has_gemini_key: Boolean(apiKeys.gemini),
        has_openai_key: Boolean(apiKeys.openai),
        has_anthropic_key: Boolean(apiKeys.anthropic),
        has_groq_key: Boolean(apiKeys.groq),
        has_openrouter_key: Boolean(apiKeys.openrouter),
      },
    });
  }

  return sendJson(res, 404, { error: `Not found: ${m} ${p}` });
});

server.listen(PORT, '127.0.0.1', () => {
  console.log(`[PK24 Live Malayalam RSS API] Running on ${BASE_URL}`);
  refreshAll().catch(console.error);
});
