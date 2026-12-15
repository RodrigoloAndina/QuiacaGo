import { mkdir, readFile, writeFile, copyFile, rm } from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const root = path.dirname(fileURLToPath(import.meta.url));
const output = path.join(root, 'dist');
if (path.dirname(output) !== root) throw new Error('Output path must remain inside legal-site.');
const draft = process.argv.includes('--draft');
const configPath = path.join(root, 'site-config.json');
let config = {};
try {
  config = JSON.parse(await readFile(configPath, 'utf8'));
} catch {}

const required = ['legalOperator', 'legalAddress', 'privacyEmail', 'privacyPhone'];
const pending = required.filter((key) => {
  const value = String(config[key] ?? '').trim();
  return !value || /pendiente|reemplazar|example\.com/i.test(value);
});
if (pending.length && !draft) {
  throw new Error(`Faltan datos legales (${pending.join(', ')}). Usá --draft sólo para una versión privada.`);
}
if (!draft && (!config.supabaseUrl || !config.supabasePublishableKey)) {
  throw new Error('Faltan Supabase URL y clave publicable para habilitar la baja externa.');
}

await rm(output, { recursive: true, force: true });
await mkdir(output, { recursive: true });
for (const file of ['index.html', 'privacy.html', 'delete-account.html', 'styles.css', 'site.js', 'privacy.js', 'delete-account.js']) {
  await copyFile(path.join(root, file), path.join(output, file));
}

const documents = JSON.parse(await readFile(path.resolve(root, '../assets/legal/documents.json'), 'utf8'));
const privacy = documents.find((document) => document.kind === 'privacy');
const replace = (value, token, fallback) => value.replaceAll(token, String(config[token.slice(2, -2)] || fallback));
const filled = [['{{operator}}', 'Responsable pendiente de confirmar razón social'],
  ['{{address}}', 'Domicilio legal pendiente de confirmar'], ['{{email}}', 'Correo de privacidad pendiente'],
  ['{{phone}}', 'Teléfono de privacidad pendiente']].reduce((text, [token, fallback]) => replace(text, token, fallback), privacy.content);
const paragraphs = filled.split(/\n\s*\n/).filter(Boolean);
const sections = paragraphs.map((block) => {
  const separator = block.indexOf('\n');
  const firstLine = separator < 0 ? block : block.slice(0, separator);
  const headingMatch = firstLine.match(/^(\d+\.\s+[^\n]+)$/);
  return { title: headingMatch?.[1] ?? 'Información', paragraphs: [headingMatch ? block.slice(firstLine.length).trim() : block.trim()].filter(Boolean) };
});
await writeFile(path.join(output, 'privacy-content.json'), JSON.stringify({ version: privacy.version, sections }, null, 2), 'utf8');
const siteConfig = {
  supabaseUrl: config.supabaseUrl || '',
  supabasePublishableKey: config.supabasePublishableKey || '',
  privacyEmail: config.privacyEmail || '',
  privacyPhone: config.privacyPhone || '',
  draft: Boolean(pending.length || !config.supabaseUrl || !config.supabasePublishableKey)
};
await writeFile(path.join(output, 'config.js'), `window.QUIACAGO_LEGAL_CONFIG = ${JSON.stringify(siteConfig)};\n`, 'utf8');
await writeFile(path.join(output, 'robots.txt'), draft ? 'User-agent: *\nDisallow: /\n' : 'User-agent: *\nAllow: /\n', 'utf8');
console.log(`Legal site ${pending.length || !config.supabaseUrl ? 'draft' : 'production'} built at ${output}`);
