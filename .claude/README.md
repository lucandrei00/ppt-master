# PPT Master in Claude Code (cloud and local)

This directory makes PPT Master a native, project-level Claude Code skill. It adds
configuration only: every original script, template, workflow, icon library, and
asset stays where it was under [`skills/ppt-master/`](../skills/ppt-master/SKILL.md).

## What is here

| Path | Purpose |
|---|---|
| `skills/ppt-master` | Symlink to `../../skills/ppt-master`. Claude Code discovers it as the `ppt-master` project skill; `SKILL_DIR` resolves to `<repo>/.claude/skills/ppt-master`, and every relative path inside the skill resolves through the link. Nothing is copied, so the skill can never drift from upstream. |
| `hooks/session-start.sh` | SessionStart hook. Puts the PPT Master venv's `bin/` first on `PATH` for the whole session, so the skill's documented `python3 …` commands run the venv interpreter without editing any skill file (`SKILL.md` is integrity-guarded by `attribution_guard.py`). In cloud sessions it also checks the venv and self-heals it when needed. |
| `settings.json` | Registers the hook. |
| `requirements-cloud.txt` | Extras installed on top of `skills/ppt-master/requirements.txt` in the cloud (see below). |

## Python interpreter

The venv is `/opt/ppt-master-venv` (Python 3.13). The hook picks the location from,
in order: `$PPT_MASTER_VENV`, the parent of `$PPT_MASTER_PYTHON`'s `bin/`, then
`/opt/ppt-master-venv`. After the hook runs, the session has:

```bash
VIRTUAL_ENV=/opt/ppt-master-venv
PPT_MASTER_PYTHON=/opt/ppt-master-venv/bin/python
PATH=/opt/ppt-master-venv/bin:...
```

Scripts that start helper processes use `sys.executable`, so they stay in the venv too.

## Dependencies

| Layer | Packages | Why |
|---|---|---|
| `skills/ppt-master/requirements.txt` (upstream) | python-pptx, PyYAML, XlsxWriter, skia-pathops, uharfbuzz, edge-tts, PyMuPDF, mammoth, markdownify, ebooklib, nbconvert, openpyxl, Pillow, numpy, requests, beautifulsoup4, curl_cffi, google-genai, flask | Core pipeline |
| `requirements-cloud.txt` | cairosvg | Full-fidelity SVG → PNG fallback in `svg_to_pptx` (otherwise reported as not installed) |
| | rapidocr, onnxruntime | OCR for the Image to PPTX profile (`image_ocr.py`); models ship inside the wheel, no runtime download |
| | python-docx | Needed by some `scripts/tests` modules to build `.docx` fixtures |
| Hook / setup script | playwright, pinned to the pre-installed Node Playwright version | `visual_review.py` and `extract_svg_pictures.py`; reuses the browsers in `$PLAYWRIGHT_BROWSERS_PATH` (never run `playwright install`) |
| System (cloud image) | LibreOffice, pandoc, ffmpeg, fontconfig + CJK fonts, Chromium | Pandoc fallback formats, rendering checks, video/audio |

Not installed on purpose: `stable_whisper` (`video_subtitles.py`, pulls in PyTorch) and
`tiktoken` (maintainer-only `prompt_audit.py`; needs a blocked download host). Install them
on demand if you need those tools.

## How a new cloud session becomes ready

1. **Environment setup script** (cloud environment "PPT Master Cloud", runs once per fresh
   container and is cached): creates `/opt/ppt-master-venv` and installs the upstream
   requirements, `requirements-cloud.txt`, and the browser-matched Playwright from the
   checked-out branch.
2. **SessionStart hook** (every start, resume, clear, compact; ~0.1 s when nothing changed):
   activates the venv. If the venv is missing or a requirements file changed since the
   last install, it installs into the venv first (hash file:
   `/opt/ppt-master-venv/.ppt-master-session-start.sha256`, outside the repository).
3. **Skill discovery**: Claude Code loads `.claude/skills/ppt-master/SKILL.md`, so the skill
   appears as `ppt-master` and triggers on presentation requests or `/ppt-master`.

The hook and skill take effect for sessions started from a branch that contains this
directory. Merge it into `main` so every new session gets it.

## Usage

Ask for a deck in plain language, or invoke the skill explicitly:

```text
/ppt-master Make a 10-page deck from docs/report.pdf
```

```text
Use ppt-master in quick mode to turn this brief into a 5-slide deck
```

The skill runs its own integrity guard, routes the request, and writes the project to
`projects/<name>_<YYYYMMDD>/`; the finished deck is in `projects/<name>_<YYYYMMDD>/exports/`.
The default route stops at its confirmation gates; Quick mode runs straight through.

Manual commands work from any directory once the hook has run:

```bash
python3 skills/ppt-master/scripts/attribution_guard.py
```

```bash
python3 skills/ppt-master/scripts/svg_to_pptx.py projects/<name>_<YYYYMMDD> --quick-generate --no-notes
```

AI image generation and some narration providers need API keys. Add them as network
secrets on the cloud environment (environment settings), never in `.env` files committed
here. Without keys, decks use native shapes, icons, and web images instead.

## Downloading generated decks

`projects/*` is git-ignored, and this repository is public: never commit decks to it.

| Method | When |
|---|---|
| **Ask Claude to send the file** (recommended) | Claude attaches `projects/<name>/exports/<deck>.pptx` to the conversation as a file card; download it from the Claude app or claude.ai. Works for any file inside the repository checkout. |
| Private repository or release | For decks you want to keep, push them to a separate private repository. |

Cloud containers are reclaimed after inactivity, so download a deck before leaving the session.

## Verifying the setup

```bash
python3 skills/ppt-master/scripts/attribution_guard.py
```

```bash
CLAUDE_CODE_REMOTE=true .claude/hooks/session-start.sh
```

```bash
cd skills/ppt-master/scripts && python3 -m unittest tests.test_pptx_geometry_import_losses
```

Test modules run one at a time (`discover` is not supported), per
[`docs/rules/code-style.md`](../docs/rules/code-style.md) §11.

## Limitations

- Fonts: the cloud image lacks Microsoft fonts (Segoe UI, Microsoft YaHei). Decks still
  name them for PowerPoint on Windows, but LibreOffice previews in the cloud use substitutes,
  and `text_measure.py` uses its bundled metrics.
- Network: the environment allows package registries and `raw.githubusercontent.com` only.
  Web-image search, `web_to_md.py` URLs, edge-tts, and AI image providers need their hosts
  allowed (or a credential saved) on the environment first.
- Local GUI servers (`confirm_ui`, `svg_editor`, `spec_review`) bind to localhost in the
  container; you cannot open them in your browser from a cloud session. The default route's
  Stage 1 confirmation happens in chat instead, or use Quick mode.
- The `.claude/` symlink needs a filesystem that supports symlinks (on Windows, enable
  Developer Mode or `git config core.symlinks true`).
