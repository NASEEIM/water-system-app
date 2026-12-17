// فحص نسخة الكمبيوتر في متصفح حقيقي: تفتح، توصل لأول شاشة، وبدون أخطاء
import puppeteer from 'puppeteer-core';

const url = process.argv[2] || 'http://127.0.0.1:8000/web/';
const browser = await puppeteer.launch({
  executablePath: process.env.CHROME || '/usr/bin/google-chrome',
  args: ['--no-sandbox', '--disable-gpu'],
});
const page = await browser.newPage();
await page.setViewport({ width: 1366, height: 800 });
const errors = [];
page.on('pageerror', (e) => errors.push('pageerror: ' + e.message));
page.on('console', (m) => {
  const t = m.text();
  if (m.type() === 'error' || /Exception|Unsupported operation|Error:/.test(t)) errors.push('console: ' + t);
});
page.on('response', (r) => {
  if (r.status() >= 400) errors.push(`http ${r.status()}: ${r.url()}`);
});
await page.goto(url, { waitUntil: 'domcontentloaded' });
let firstFrame = false;
try {
  await page.waitForFunction(() => !document.getElementById('loading'), { timeout: 90000 });
  firstFrame = true;
} catch (_) {}
await new Promise((r) => setTimeout(r, 8000));
// نشغّل قراءة الشاشة (semantics) عشان نقرأ النصوص الظاهرة
await page.evaluate(() => {
  const b = document.querySelector('flt-semantics-placeholder');
  if (b) b.click();
});
await new Promise((r) => setTimeout(r, 3000));
const text = await page.evaluate(() => document.body.innerText || '');
console.log('FIRST_FRAME=' + firstFrame);
console.log('VISIBLE_TEXT=' + text.replace(/\s+/g, ' ').slice(0, 600));
console.log('ERRORS=' + errors.length);
for (const e of errors.slice(0, 30)) console.log('  ' + e.slice(0, 300));
await browser.close();
// في الفحص الموقع على عنوان غير السيرفر، فطلبات السيرفر تنمنع (CORS). في الحقيقي نفس العنوان.
const bad = errors.filter((e) =>
  !/favicon|fonts\.gstatic|CORS policy|ERR_FAILED|app\.aldawadiya\.org|Failed to load resource: the server responded with a status of 404/.test(e));
process.exit(firstFrame && bad.length === 0 ? 0 : 1);
