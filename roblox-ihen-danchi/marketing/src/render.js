// art.html の各絵柄を、Roblox に上げるサイズの PNG に書き出す。
// 使い方: node marketing/src/render.js   （Playwright が必要）
const { chromium } = require("playwright");
const path = require("path");

const SRC = "file://" + path.join(__dirname, "art.html");
const OUT = path.join(__dirname, "..");
const JOBS = [
  { v: "icon", w: 512, h: 512, file: "icon_512.png" },
  { v: "thumb1", w: 1920, h: 1080, file: "thumbnail_1_title.png" },
  { v: "thumb2", w: 1920, h: 1080, file: "thumbnail_2_anomaly.png" },
  { v: "thumb3", w: 1920, h: 1080, file: "thumbnail_3_escape.png" },
];

(async () => {
  const browser = await chromium.launch();
  for (const job of JOBS) {
    const page = await browser.newPage({ viewport: { width: job.w, height: job.h }, deviceScaleFactor: 1 });
    await page.goto(`${SRC}?v=${job.v}`);
    await page.waitForSelector("body[data-ready='1']", { timeout: 30000 });
    await page.waitForTimeout(300);
    await page.screenshot({ path: path.join(OUT, job.file), clip: { x: 0, y: 0, width: job.w, height: job.h } });
    await page.close();
    console.log("wrote", job.file);
  }
  await browser.close();
})();
