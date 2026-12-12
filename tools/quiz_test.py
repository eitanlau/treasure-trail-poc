# Automated test of the English quizzes: answers every stop (one wrong answer + help first) and saves screenshots.
# Needs a local three.module.js (npm i three@0.160.0) and: pip install playwright && playwright install chromium
import asyncio
from playwright.async_api import async_playwright
THREE = open('node_modules/three/build/three.module.js', 'rb').read()
SHOTS = 'playtest-output/quiz'

ANSWER_JS = """() => {
  const g = window.__game, q = g.quiz; if (!q) return null;
  const d = q.d;
  if (d.scramble) return {type:'scramble', word: d.answer, tiles: [...document.querySelectorAll('[data-tile]')].map(t => t.textContent)};
  const k = d.opts.findIndex(o => o.key === d.answer);
  const wrongK = d.opts.findIndex(o => o.key !== d.answer);
  return {type:'opt', k, wrongK, i: q.i, n: q.items.length, kind: q.items[q.i].type};
}"""

async def answer_all(pg, label, wrong_first=False):
    seen = set()
    while True:
        info = await pg.evaluate(ANSWER_JS)
        if not info:
            return
        if info['type'] == 'scramble':
            used = set()
            for ch in info['word']:
                idx = next(i for i, t in enumerate(info['tiles']) if t == ch and i not in used)
                used.add(idx)
                await pg.click(f'[data-tile="{idx}"]')
            if 'scramble' not in seen:
                seen.add('scramble'); await pg.screenshot(path=f'{SHOTS}/{label}_scramble.png')
        else:
            if info['kind'] not in seen:
                seen.add(info['kind']); await pg.screenshot(path=f'{SHOTS}/{label}_{info["kind"]}.png')
            if wrong_first and info['i'] == 0:
                await pg.click(f'.opt[data-k="{info["wrongK"]}"]')
                await pg.wait_for_timeout(300)
                await pg.click('.help')
                await pg.wait_for_timeout(300)
                await pg.screenshot(path=f'{SHOTS}/{label}_wrong_help.png')
            await pg.click(f'.opt[data-k="{info["k"]}"]', force=True)
        # wait for the next question (or the quiz to close)
        prev = await pg.evaluate("() => window.__game.quiz ? window.__game.quiz.i : -1")
        for _ in range(40):
            await pg.wait_for_timeout(250)
            cur = await pg.evaluate("() => window.__game.quiz ? window.__game.quiz.i : -1")
            if cur != prev:
                break

async def main():
    import os; os.makedirs(SHOTS, exist_ok=True)
    async with async_playwright() as p:
        b = await p.chromium.launch(args=['--use-angle=swiftshader', '--enable-unsafe-swiftshader'])
        pg = await b.new_page(viewport={'width': 1100, 'height': 760})
        errs = []
        pg.on('pageerror', lambda e: errs.append(str(e)))
        async def route(r):
            u = r.request.url
            if 'three.module' in u: await r.fulfill(body=THREE, content_type='application/javascript')
            elif 'fonts.g' in u: await r.fulfill(body='', content_type='text/css')
            else: await r.continue_()
        await pg.route('**/*', route)
        await pg.goto('' + __import__('pathlib').Path(__file__).resolve().parent.parent.joinpath('web','index.html').as_uri() + '')
        await pg.wait_for_timeout(3500)
        await pg.click('#playBtn', force=True)
        await pg.wait_for_timeout(4000)
        # walk to station 1 by tapping until the quiz opens
        for _ in range(20):
            if await pg.evaluate("() => !!window.__game.quiz"): break
            pos = await pg.evaluate("""() => { const g = window.__game, s = g.STATIONS[0];
              const v = new g.player.position.constructor(s.x, g.height(s.x,s.z), s.z).project(g.camera);
              return [(v.x*.5+.5)*innerWidth, (-v.y*.5+.5)*innerHeight]; }""")
            await pg.mouse.click(max(5, min(pos[0], 1095)), max(5, min(pos[1], 755)))
            await pg.wait_for_timeout(900)
        print('quiz opened by walking:', await pg.evaluate("() => !!window.__game.quiz"))
        await answer_all(pg, '1', wrong_first=True)
        await pg.wait_for_timeout(1200)
        print('after station 1:', await pg.evaluate("[...window.__game.collected]"))
        for i in range(1, 5):
            await pg.evaluate(f"() => window.__game.openQuiz(window.__game.STATIONS[{i}])")
            await pg.wait_for_timeout(300)
            await answer_all(pg, str(i + 1))
            await pg.wait_for_timeout(800)
        await pg.wait_for_timeout(3000)
        print('collected:', await pg.evaluate("[...window.__game.collected]"))
        await pg.screenshot(path=f'{SHOTS}/final.png')
        # narrow phone layout check of the hardest card
        await pg.set_viewport_size({'width': 390, 'height': 800})
        await pg.evaluate("() => { document.getElementById('finale').classList.add('hidden'); window.__game.openQuiz(window.__game.STATIONS[4]); }")
        await pg.wait_for_timeout(500)
        await pg.screenshot(path=f'{SHOTS}/phone_translate.png')
        print('JS errors:', errs or 'none')
        await b.close()

asyncio.run(main())
