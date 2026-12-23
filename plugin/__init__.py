"""vw-exec plugin for Hermes Agent.

Registers the bundled skill and injects prompt.md as an always-on system prompt
section. The section has to be always on: "never print the environment" matters
most in sessions about something else, which is exactly when an on-demand skill
would never load.

The plugin makes no network calls, runs no commands and reads no credentials.
vw-exec itself runs in the terminal sandbox, when the agent calls it.
"""

from __future__ import annotations

import re
from pathlib import Path

from hermes_yaml import safe_load

_DIR = Path(__file__).parent
_COMMENT = re.compile(r"<!--.*?-->\s*", re.S)
_FRONTMATTER = re.compile(r"\A---\n(.*?)\n---\n", re.S)

# Hermes DROPS a section over this size rather than truncating it, with only a
# log warning to show for it. The paragraph is about 700 characters today.
_MAX_CHARS = 2000

# The manifest name, read from plugin.yaml: the capability probe that
# `hermes plugins validate` and plugin-catalog CI run passes register() a
# stand-in context with only the public register_* surface.
_NAME = safe_load((_DIR / "plugin.yaml").read_text(encoding="utf-8"))["name"]


def _prompt() -> str:
    return _COMMENT.sub("", (_DIR / "prompt.md").read_text(encoding="utf-8")).strip()


def _frontmatter(skill_md: Path) -> dict:
    match = _FRONTMATTER.match(skill_md.read_text(encoding="utf-8"))
    return (safe_load(match.group(1)) or {}) if match else {}


def register(ctx):
    for child in sorted((_DIR / "skills").iterdir()):
        skill_md = child / "SKILL.md"
        if child.is_dir() and skill_md.exists():
            # The skills list shows the description passed here, not the
            # SKILL.md's own, so without it the skill lists blank.
            meta = _frontmatter(skill_md)
            ctx.register_skill(child.name, skill_md, meta.get("description", ""), meta)

    ctx.register_system_prompt_section(f"{_NAME}.secrets", _prompt(), max_chars=_MAX_CHARS)
