# PPT Master in Claude Code (cloud and local)

This directory makes PPT Master a native, project-level Claude Code skill. It adds
configuration only: every original script, template, workflow, icon library, and
asset stays where it was under [`skills/ppt-master/`](../skills/ppt-master/SKILL.md).

## What is here

| Path | Purpose |
|---|---|
| `skills/ppt-master` | Symlink to `../../skills/ppt-master`. Claude Code discovers it as the `ppt-master` project skill; `SKILL_DIR` resolves to `<repo>/.claude/skills/ppt-master`, and every relative path inside the skill resolves through the link. Nothing is copied, so the skill can never drift from upstream. |
| `hooks/session-start.sh` | SessionStart hook. Puts the PPT Master venv's `bin/` first on `PATH` for the whole session, so the skill's documented `python3 …` commands run the venv interpreter without editing any skill file (`SKILL.md` is integrity-guarded by `attribution_guard.py`). In cloud sessions it also checks the venv and the preview fonts, self-heals them when needed, and links `fonts/ppt-master-fonts.conf`. |
| `fonts/ppt-master-fonts.conf` | fontconfig aliases mapping Office faces to free preview fonts (see [Fonts](#fonts)). Linked only in cloud sessions. |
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
| | mammoth `>=1.6.0,<1.13.1` | **Temporary** constraint. mammoth 1.13.1 escapes `&`, `<`, `>` in its Markdown writer, so DOCX → Markdown emits `R\&D` / `\<b\>` and `tests.test_source_literal_text` fails (2 tests); 1.13.0 and 1.12.x pass. Remove once upstream adapts. |
| Hook / setup script | playwright, pinned to the pre-installed Node Playwright version | `visual_review.py` and `extract_svg_pictures.py`; reuses the browsers in `$PLAYWRIGHT_BROWSERS_PATH` (never run `playwright install`) |
| Setup script / hook (apt) | fonts-noto-cjk, fonts-noto-core, fonts-open-sans | Preview fonts (see [Fonts](#fonts)) |
| System (cloud image) | LibreOffice, pandoc, ffmpeg, fontconfig, Chromium, Liberation / Carlito / Caladea / DejaVu / FreeFont / WenQuanYi | Pandoc fallback formats, rendering checks, video/audio |

### Optional tools evaluated and not installed

| Tool | Installs? | Benefit here | Decision |
|---|---|---|---|
| `tiktoken` | Yes (pip wheel) | Exact token counts in `page_context.py` (otherwise reported `unavailable`) and the maintainer-only `prompt_audit.py`. It downloads its encoding from `openaipublic.blob.core.windows.net` at first use, which the environment blocks, so `get_encoding("o200k_base")` fails. | Not installed: informational only, and it needs another host |
| `svglib` + `reportlab` | Yes (reportlab 5 also needs `rlPyCairo`/`pycairo`, both wheels) | Only used by `svg_to_pptx` when `cairosvg` is missing. With all four installed, `renderPM` failed on a gradient test SVG that `cairosvg` renders correctly. | Not installed: no benefit while `cairosvg` works |
| ImageMagick 7 (`magick`) | No: Ubuntu 24.04 ships 6.9.12 only; IM7 binaries come from imagemagick.org / GitHub releases (not allowed hosts) | `pptx_to_svg` uses `magick` only to preview EMF/WMF pictures when importing a PPTX. The installed IM6 has no EMF/WMF decoder, and IM7's EMF coder is Windows-only, so IM7 would not cover EMF either. Without it the original EMF/WMF stays in the manifest. | Not installed |
| `stable_whisper` | Yes (pulls in PyTorch) | `video_subtitles.py` only | Not installed: size; install on demand |

## How a new cloud session becomes ready

1. **Environment setup script** (cloud environment "PPT Master Cloud", runs once per fresh
   container and is cached): installs the preview fonts with apt, creates
   `/opt/ppt-master-venv`, and installs the upstream requirements, `requirements-cloud.txt`,
   and the browser-matched Playwright from the checked-out branch. The script is stored on
   the environment (Settings), not in this repository.
2. **SessionStart hook** (every start, resume, clear, compact; ~0.1 s when nothing changed):
   activates the venv. If the venv is missing or a requirements file changed since the
   last install, it installs into the venv first (hash file:
   `/opt/ppt-master-venv/.ppt-master-session-start.sha256`, outside the repository).
   It installs the preview fonts if they are missing (about 10 s, once) and links the
   font aliases into `~/.config/fontconfig/conf.d/`.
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

## Fonts

Decks name the Office faces their PowerPoint delivery target has (Arial and Microsoft YaHei
are the most common in the skill's references and templates). None can be redistributed, so
cloud previews (LibreOffice, Chromium in `visual_review.py`, CairoSVG) need free substitutes.
This changes only previews: exported PPTX files keep the Office names, and `text_measure.py`
and the quality checker use the skill's bundled Office metrics, not system fonts.

| Office face (as named in decks) | Preview substitute | Source / licence | How close |
|---|---|---|---|
| Arial, Times New Roman, Courier New | Liberation Sans / Serif / Mono | Image, OFL | Metric-compatible (0.0% line width) |
| Calibri, Cambria | Carlito, Caladea | Image, OFL | Metric-compatible (Calibri 0.0%, Cambria −5.5%) |
| Segoe UI (and Semibold/Light) | Open Sans | `fonts-open-sans`, Apache-2.0 | +6.1% line width (the image default, Inter, is +9.9%) |
| Tahoma, Trebuchet MS | Open Sans | as above | +4.0%, +4.5% |
| Verdana | DejaVu Sans | Image | −0.9% |
| Georgia | Bitstream Charter | Image | −0.4% (DejaVu Serif before: +16.7%) |
| Garamond | FreeSerif | Image | +2.6% |
| Microsoft YaHei, DengXian, SimHei, PingFang SC | Noto Sans CJK SC | `fonts-noto-cjk`, OFL-1.1 | Same design family as Source Han Sans |
| SimSun, KaiTi, FangSong, STZhongsong | Noto Serif CJK SC | as above | Serif instead of a sans fallback |
| Microsoft JhengHei, PMingLiU | Noto Sans / Serif CJK TC | as above | Traditional Chinese glyph forms |
| Yu Gothic, Meiryo, MS Gothic / Yu Mincho, MS Mincho | Noto Sans / Serif CJK JP | as above | Japanese glyph forms (were Chinese forms before) |
| Malgun Gothic, Gulim, Dotum / Batang | Noto Sans / Serif CJK KR | as above | Korean |
| Leelawadee UI, Nirmala UI, David, Traditional Arabic | Noto Sans Thai / Devanagari / Hebrew / Arabic | `fonts-noto-core`, OFL-1.1 | Sans script faces (Thai was a serif fallback before) |

Line-width figures compare a sample sentence against the skill's own advance table
(`skills/ppt-master/scripts/svg_to_pptx/drawingml/font_advances.json`). Remaining gaps:
- No free Segoe UI clone is reachable. Microsoft's OFL Selawik (the source of the skill's
  Segoe UI table) ships only as GitHub release assets, which the environment cannot download.
- Arabic and Hebrew glyphs inside a Latin-named run (for example `Tahoma`) still come from
  each renderer's own fallback (FreeSerif in LibreOffice, DejaVu Sans / Liberation Serif in
  Chromium). A fontconfig prefer list or a language rule does not change that.
- Aptos (the newer Office default) has no mapping and renders with the image default.

The `fonts-noto-cjk` and `fonts-noto-core` copyright files also list GPL-3+, which covers
Debian packaging scripts only; the font files are OFL-1.1.

## Network domains

The environment allows package registries and `raw.githubusercontent.com`. Hosts below are
read from the skill's code and were not opened in this environment (they are blocked).

### Openverse and Wikimedia image search (no API key)

`image_search.py` tries Openverse, then Wikimedia Commons. A blocked or failed download is
recoverable: the search moves on to the next candidate.

| Host | Used for | Needed by |
|---|---|---|
| `api.openverse.org` | Search (`/v1/images/`) and Openverse's thumbnail proxy (previews for non-Wikimedia results) | Openverse |
| `commons.wikimedia.org` | Search and metadata (`/w/api.php`); preview redirects (`Special:Redirect/file`) | Wikimedia; Openverse results sourced from Wikimedia |
| `upload.wikimedia.org` | Original files and `thumburl` previews | Wikimedia; Openverse results sourced from Wikimedia |
| `live.staticflickr.com` (optional) | Originals of Flickr-sourced Openverse results, Openverse's largest source | Openverse originals from Flickr |

**Minimum:** the first three hosts. Openverse returns each original on its source's own host,
so other sources (museums, smaller archives) still fail to download, and the search falls
back to the next candidate. Pexels (`api.pexels.com`, `PEXELS_API_KEY`) and Pixabay
(`pixabay.com`, `PIXABAY_API_KEY`) are keyed providers. Allow hosts in the environment
settings as exact names; never switch the environment to unrestricted access.

### AI image generation providers

Select one with `IMAGE_BACKEND`. Put its key in the environment as a network secret for the
API host, never in a committed `.env`. Every provider is paid or quota-limited; none were
called in this environment. `*_MODEL` and `*_BASE_URL` overrides exist for each.

| `IMAGE_BACKEND` | Key variable(s) | API host | Image returned as |
|---|---|---|---|
| `gemini` | `GEMINI_API_KEY` | `generativelanguage.googleapis.com` (google-genai SDK) | Inline bytes |
| `openai` | `OPENAI_API_KEY` | `api.openai.com` (or `OPENAI_BASE_URL`) | Inline base64, or a URL |
| `stability` | `STABILITY_API_KEY` | `api.stability.ai` | Inline bytes |
| `bfl` | `BFL_API_KEY` | `api.bfl.ai` | Result URL |
| `ideogram` | `IDEOGRAM_API_KEY` | `api.ideogram.ai` | Result URL |
| `fal` | `FAL_KEY` (or `FAL_API_KEY`) | `fal.run` | Result URL |
| `replicate` | `REPLICATE_API_TOKEN` (or `REPLICATE_API_KEY`) | `api.replicate.com` | Result URL |
| `openrouter` | `OPENROUTER_API_KEY` | `openrouter.ai` | Result URL |
| `minimax` | `MINIMAX_API_KEY` | `api.minimaxi.com` (default); `api.minimax.io` via `MINIMAX_BASE_URL` | Base64 or URL |
| `qwen` | `QWEN_API_KEY` (or `DASHSCOPE_API_KEY`) | `dashscope-intl.aliyuncs.com` | Result URL |
| `zhipu` | `ZHIPU_API_KEY` (or `BIGMODEL_API_KEY`) | `open.bigmodel.cn` | Result URL |
| `volcengine` | `ARK_API_KEY` / `VOLCENGINE_API_KEY` (Ark, default) or `LAS_API_KEY` (LAS) | `ark.cn-beijing.volces.com`, `operator.las.cn-beijing.volces.com` | Result URL |
| `tencent` | `TENCENT_API_KEY` (or `TOKENHUB_API_KEY`) | `tokenhub.tencentmaas.com` | Base64 or URL |
| `modelscope` | `MODELSCOPE_API_KEY` | `api-inference.modelscope.cn` | Result URL |
| `siliconflow` | `SILICONFLOW_API_KEY` | `api.siliconflow.cn` | Result URL |

"Result URL" providers return the finished image on a provider-chosen storage or CDN host,
which the code does not fix and which must also be allowed. The first blocked download names
it in the `[agent-proxy]` message.

Narration providers (`edge-tts` uses `speech.platform.bing.com`, plus ElevenLabs, OpenAI and
others) follow the same pattern. See `.env.example` for every key.

## Verified motion features

These were tested in this environment without paid services, by exporting a 3-slide deck
and reading back its PPTX XML:
- A deterministic Morph pair (`morph.pairs`, `morph_by: object`) is written as
  `p159:morph option="byObject"` with a `fade` fallback, and both endpoints are named
  `!!<key>`.
- A custom `animations.json` sequence (entrance → motion path → emphasis → entrance → exit)
  validates (`animation_config.py validate`) and exports in order.
- The sound pass (`sound_sync.py`) embeds a transition `.wav` and an object-animation `.wav`
  that are byte-identical to the bundled CC0 files.
- LibreOffice opens and renders the deck.

Not verified: playback in PowerPoint itself, and narrated MP4 output (needs a TTS host or key).

## Limitations

- Fonts: previews use the free substitutes above, not the Office fonts. See [Fonts](#fonts)
  for the remaining gaps.
- Network: the environment allows package registries and `raw.githubusercontent.com` only.
  Web-image search, `web_to_md.py` URLs, edge-tts, and AI image providers need their hosts
  allowed (or a credential saved) on the environment first; see
  [Network domains](#network-domains).
- Local GUI servers (`confirm_ui`, `svg_editor`, `spec_review`) bind to localhost in the
  container; you cannot open them in your browser from a cloud session. The default route's
  Stage 1 confirmation happens in chat instead, or use Quick mode.
- The `.claude/` symlink needs a filesystem that supports symlinks (on Windows, enable
  Developer Mode or `git config core.symlinks true`).
