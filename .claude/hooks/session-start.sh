#!/bin/bash
# PPT Master — Claude Code SessionStart hook.
#
# 1. Activates the PPT Master virtual environment for the whole session by putting
#    its bin/ first on PATH (via $CLAUDE_ENV_FILE). The skill's documented commands
#    use bare `python3`; with this in place they resolve to the venv interpreter
#    without editing any original skill file (SKILL.md is integrity-guarded).
# 2. In Claude Code cloud sessions only: verifies the venv and self-heals it (creates
#    it and installs requirements) when the environment setup script did not, e.g.
#    when the session runs in an environment other than "PPT Master Cloud".
#
# Idempotent; installs run only when a requirements file changed since the last
# successful install (hash file lives inside the venv, outside the repository).
set -euo pipefail

PROJECT_DIR="${CLAUDE_PROJECT_DIR:-$(cd "$(dirname "$0")/../.." && pwd)}"
SKILL_DIR="$PROJECT_DIR/skills/ppt-master"

# Venv location: $PPT_MASTER_VENV, else derived from $PPT_MASTER_PYTHON, else default.
if [ -n "${PPT_MASTER_VENV:-}" ]; then
  VENV="$PPT_MASTER_VENV"
elif [ -n "${PPT_MASTER_PYTHON:-}" ]; then
  VENV="$(dirname "$(dirname "$PPT_MASTER_PYTHON")")"
else
  VENV="/opt/ppt-master-venv"
fi
PY="$VENV/bin/python"

log() { echo "[ppt-master] $*" >&2; }

if [ "${CLAUDE_CODE_REMOTE:-}" = "true" ]; then
  if [ ! -x "$PY" ]; then
    log "venv missing at $VENV; creating it"
    python3 -m venv "$VENV"
    "$PY" -m pip install --quiet --upgrade pip setuptools wheel
  fi

  hashes="$VENV/.ppt-master-session-start.sha256"
  if ! (cd "$PROJECT_DIR" && sha256sum --check --status "$hashes" 2>/dev/null); then
    rm -f "$hashes"
    log "installing PPT Master requirements into $VENV"
    "$PY" -m pip install --quiet --disable-pip-version-check \
      -r "$SKILL_DIR/requirements.txt" \
      -r "$PROJECT_DIR/.claude/requirements-cloud.txt"
    (cd "$PROJECT_DIR" && sha256sum \
      .claude/hooks/session-start.sh \
      .claude/requirements-cloud.txt \
      requirements.txt \
      skills/ppt-master/requirements.txt > "$hashes") || rm -f "$hashes"
  fi

  # Python Playwright must match the pre-installed Node Playwright so that it finds
  # the browsers already in $PLAYWRIGHT_BROWSERS_PATH (never run `playwright install`).
  node_pw_json="${NODE_PATH:-/usr/local/lib/node_modules_global}/playwright/package.json"
  if [ -f "$node_pw_json" ]; then
    want="$(python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1]))["version"])' "$node_pw_json")"
    have="$("$PY" -I -c 'from importlib.metadata import version; print(version("playwright"))' 2>/dev/null || true)"
    if [ -n "$want" ] && [ "$want" != "$have" ]; then
      log "installing Python playwright==$want (matches pre-installed browsers)"
      "$PY" -m pip install --quiet --disable-pip-version-check "playwright==$want" \
        || log "WARNING: playwright==$want unavailable; visual review will be degraded"
    fi
  fi
fi

if [ -x "$PY" ]; then
  if [ -n "${CLAUDE_ENV_FILE:-}" ]; then
    {
      echo "export VIRTUAL_ENV=\"$VENV\""
      echo "export PPT_MASTER_PYTHON=\"$PY\""
      echo "export PATH=\"$VENV/bin:\$PATH\""
    } >> "$CLAUDE_ENV_FILE"
  fi
  log "python3 -> $PY ($("$PY" -c 'import sys; print(sys.version.split()[0])'))"
else
  log "WARNING: PPT Master venv not found at $VENV; python3 is the system interpreter."
  log "Install dependencies with: python3 -m pip install -r skills/ppt-master/requirements.txt"
fi
exit 0
