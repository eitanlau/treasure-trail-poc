# Treasure Trail – POC

A proof of concept for a game-based app that will help children with social needs practise social skills and connect with other children safely. It's built to feel like a game rather than a lesson: nice graphics and almost no written instructions.

This first POC proves the basics: a good-looking 3D world that runs in the browser, a child-friendly way to move around, wordless guidance, rewards, and an easy way to share it for playtests.

![Gameplay](docs/screenshots/gameplay.png)

## What's in the repo

| Folder | What it is | Status |
|---|---|---|
| `web/` | **The current POC.** A single-file 3D web game (Three.js). | Playable |
| `roblox-prototype/` | The first attempt on Roblox (Luau scripts for Rojo/Studio). Parked, see "Why web, not Roblox" below. | Unfinished, kept for reference |
| `tools/` | `playtest.py`: an automated headless-browser playtest that takes screenshots. | Working |
| `docs/` | Screenshots and notes. | |

## The game (web POC)

- The child taps the **Play** button, then taps anywhere on the island to walk there (arrow keys/WASD on a computer). There's also a big jump button.
- A **glowing beam, a bouncing arrow and a trail of dots** point to the next stop. If the child doesn't move for a few seconds, an animated hand shows where to tap.
- **5 stops:** Starter Village → Sunflower Field → Mushroom Grove → Lighthouse Beach → Crystal Peak. Each gives a prize (map, star, gem, shell, crown) with confetti and a chime, and the prize flies into the tray at the bottom of the screen.
- A celebration screen at the end, with a "play again" button.
- Music and sound effects are made in the browser (Web Audio). All the graphics are built in code: no image or sound files, nothing to license.

### Run it

Open `web/index.html` in Chrome, Safari or Edge. It needs an internet connection, because it loads Three.js 0.160.0 from the jsDelivr CDN. It works on computers, tablets and phones that support WebGL.

**Play online:** https://eitanlau.github.io/treasure-trail-poc/

Each push to `main` that changes `web/` redeploys the game to GitHub Pages (`.github/workflows/pages.yml`). One-time setup: go to **Settings → Pages** and set Source to **GitHub Actions**.

### Automated playtest

```bash
pip install playwright && playwright install chromium
python tools/playtest.py            # screenshots go to playtest-output/
```

### Where to change things

Everything is in `web/index.html`:
- `STATIONS`: positions, colours and prize of each stop
- `height()`: the island shape (hills, mountains, flattened paths)
- `THEMES`: the decoration around each stop
- `prizeMesh()`: the 3D prize models; `ICONS`: the tray icons
- `sfx` / `startMusic()`: the sounds

## English lessons for Maya

To win each prize, the child answers English questions taken from a 4th-grade review worksheet. Every instruction and question is read aloud in Hebrew and English (the browser's built-in speech), and every 🔊 button repeats it.

| Stop | Prize | Exercise |
|---|---|---|
| Starter Village | Map | What does the word mean? (English word → Hebrew meaning) |
| Sunflower Field | Star | Unscramble the letters into the English word |
| Mushroom Grove | Gem | Choose the missing word in the sentence |
| Lighthouse Beach | Shell | Match the question to its answer |
| Crystal Peak | Crown | Translate the sentence into Hebrew + who says it, Miranda or Jack? |

- A wrong answer gets a gentle "כמעט! נסי שוב" (almost, try again). After two misses the 💡 help appears by itself: the Hebrew translation, the first letter, or one wrong answer removed.
- Questions are picked at random from the worksheet each time, so a replay is different.
- All lesson content is in the `WORDS`, `COMPLETE`, `QA`, `TRANSLATE`, `PEOPLE` and `WHO` arrays in `web/index.html`. To teach a new worksheet, replace those arrays.
- Worksheet fixes: "broa" was missing a letter, so it's scrambled as "daorb"; "Do you have a homework?" is taught as "Do you have homework?".
- Hebrew speech needs a Hebrew voice on the device. iPhone/iPad and Android have one built in; on Windows it may need the Hebrew language pack. Without one, the Hebrew text is still on screen.

## Why web, not Roblox

Roblox was the first idea, but its 2026 child-safety rules work against the core goal of connecting children:
- Roblox Kids accounts (ages 5–8) have all chat off unless a parent turns it on.
- The Kids/Select catalogues exclude games with social hangouts or one-to-one chat.
- Developers can't control who meets whom: no small invite-only groups, and no parent or therapist view.
- Publishing to all ages needs ID verification, 2FA, a fee or subscription, and a review.

The plan is to own the experience instead: start on the web (fast to share, nothing to install), then move to Unity or a web app when needed.

## Roadmap

1. **Now – POC:** world, movement, guidance, rewards, shareable link. ✅
2. **Social moments (single player):** characters at each stop show a feeling or a situation (sad, left out, wants to share), and the child answers with pictures and gestures. Designed with a child psychologist or occupational therapist.
3. **Safe multiplayer:** invite-only groups of 3–6 children approved by parents or a therapist. Kids communicate with emotes, gestures and stickers, not free chat. An adult can watch.
4. **Platform:** accounts with parental consent, saved progress, privacy-safe analytics, a parent/therapist dashboard, and compliance with children's privacy law (COPPA, GDPR-K, local law).

## Inspiration and evidence

- **Secret Agent Society:** a game-based social-skills programme for ages 8–12 with randomised controlled trials behind it. The game is paired with small groups and parent/teacher involvement.
- **Autcraft:** a private, whitelisted Minecraft server for autistic children and their families. It shows the value of a closed, moderated space.
