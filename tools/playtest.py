"""Automated playtest: opens the web game in headless Chrome, walks to the first
stations by tapping, then forces the finale, saving screenshots and printing
any JavaScript errors.

Usage:
    pip install playwright && playwright install chromium
    python tools/playtest.py [--chrome /path/to/chrome] [--three /path/to/three.module.js]

--three serves a local copy of three.module.js instead of the CDN (handy offline).
"""
import argparse
import asyncio
import pathlib

from playwright.async_api import async_playwright

ROOT = pathlib.Path(__file__).resolve().parent.parent
GAME = (ROOT / "web" / "index.html").as_uri()
OUT = ROOT / "playtest-output"

NEXT_STATION_ON_SCREEN = """(() => {
  const g = window.__game;
  const s = g.STATIONS.find(s => !g.collected.has(s.id));
  if (!s) return null;
  const v = new g.player.position.constructor(s.x, g.height(s.x, s.z), s.z).project(g.camera);
  return [(v.x * .5 + .5) * innerWidth, (-v.y * .5 + .5) * innerHeight, s.id];
})()"""


async def main(args):
    OUT.mkdir(exist_ok=True)
    three = pathlib.Path(args.three).read_bytes() if args.three else None
    async with async_playwright() as p:
        launch = {"args": ["--use-angle=swiftshader", "--enable-unsafe-swiftshader", "--ignore-gpu-blocklist"]}
        if args.chrome:
            launch["executable_path"] = args.chrome
        browser = await p.chromium.launch(**launch)
        page = await browser.new_page(viewport={"width": 1280, "height": 760})
        errors = []
        page.on("pageerror", lambda e: errors.append(str(e)))

        if three:
            async def route(r):
                if "three.module.js" in r.request.url:
                    await r.fulfill(body=three, content_type="application/javascript")
                else:
                    await r.continue_()
            await page.route("**/*", route)

        await page.goto(GAME)
        await page.wait_for_timeout(4000)
        await page.screenshot(path=str(OUT / "1_title.png"))
        await page.click("#playBtn", force=True)  # button pulses, so skip the stability check
        await page.wait_for_timeout(5000)

        for stop in range(args.walk):
            for _ in range(15):
                st = await page.evaluate(NEXT_STATION_ON_SCREEN)
                if not st:
                    break
                await page.mouse.click(min(max(st[0], 5), 1275), min(max(st[1], 5), 755))
                await page.wait_for_timeout(900)
                if st[2] in await page.evaluate("[...window.__game.collected]"):
                    break
            await page.screenshot(path=str(OUT / f"2_stop{stop + 1}.png"))
            print("collected:", await page.evaluate("[...window.__game.collected]"))

        await page.evaluate("(() => { const g = window.__game; for (const s of g.STATIONS) if (!g.collected.has(s.id)) g.collect(s); })()")
        await page.wait_for_timeout(3500)
        await page.screenshot(path=str(OUT / "3_finale.png"))
        print("JS errors:", errors or "none")
        await browser.close()


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--chrome")
    ap.add_argument("--three")
    ap.add_argument("--walk", type=int, default=2, help="stations to reach by tapping before forcing the finale")
    asyncio.run(main(ap.parse_args()))
