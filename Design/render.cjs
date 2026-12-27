// 標準入力の [{svg, path, scale}] を、256×256 の scale 倍の PNG に描く。build_icons.py から呼ばれる。
const { chromium } = require('playwright');
const jobs = JSON.parse(require('fs').readFileSync(0, 'utf8'));

(async () => {
  const browser = await chromium.launch();
  for (const scale of new Set(jobs.map((job) => job.scale))) {
    const page = await browser.newPage({ viewport: { width: 256, height: 256 }, deviceScaleFactor: scale });
    for (const job of jobs.filter((job) => job.scale === scale)) {
      await page.setContent(`<body style="margin:0;background:transparent">${job.svg}</body>`);
      await page.screenshot({ path: job.path, omitBackground: true });
    }
  }
  await browser.close();
})();
