#!/usr/bin/env bats
# Checks the Hermes plugin in plugin/ without Python or Hermes: the rules in
# CLAUDE.md that a change could break silently. `hermes plugins validate`
# is the full check, and needs a Hermes install.

bats_require_minimum_version 1.5.0

setup() {
    ROOT="$BATS_TEST_DIRNAME/.."
    PLUGIN="$ROOT/plugin"
}

# prompt.md as Hermes injects it: HTML comments removed, then trimmed.
rendered_prompt() {
    awk '
        /<!--/ { skip = 1 }
        !skip { print }
        /-->/ { skip = 0 }
    ' "$PLUGIN/prompt.md" | sed '/./,$!d'
}

@test "plugin version is the newest changelog version" {
    version=$(sed -n 's/^version: *//p' "$PLUGIN/plugin.yaml")
    newest=$(sed -n 's/^## \([0-9][0-9.]*\) .*/\1/p' "$ROOT/CHANGELOG.md" | head -n 1)
    [ -n "$version" ]
    [ "$version" = "$newest" ]
}

@test "the script and plugin versions match" {
    version=$(sed -n 's/^version: *//p' "$PLUGIN/plugin.yaml")
    script=$(sed -n 's/^_vw_version=//p' "$ROOT/vw-exec")
    [ -n "$script" ]
    [ "$script" = "$version" ]
}

@test "the prompt section fits under _MAX_CHARS" {
    max=$(sed -n 's/^_MAX_CHARS = \([0-9]*\)$/\1/p' "$PLUGIN/__init__.py")
    chars=$(rendered_prompt | wc -m)
    [ -n "$max" ]
    [ "$chars" -gt 100 ]
    [ "$chars" -lt "$max" ]
}

@test "the prompt section is one paragraph with no comment left in it" {
    run rendered_prompt
    [ "${#lines[@]}" -eq 1 ]
    [[ "$output" != *"<!--"* ]]
    [[ "$output" != *"-->"* ]]
}

@test "the skill the prompt names is bundled, under its own name" {
    name=$(sed -n 's/^name: *//p' "$PLUGIN/plugin.yaml")
    [ "$name" = vw-exec ]
    rendered_prompt | grep -qF "\`$name:vw-exec\`"
    [ "$(sed -n 's/^name: *//p' "$PLUGIN/skills/vw-exec/SKILL.md")" = vw-exec ]
}

@test "plugin/ is self-contained" {
    run grep -rn '\.\./' "$PLUGIN"
    [ "$status" -eq 1 ]
}

@test "plugin/ never names printenv, which the install scan blocks" {
    run grep -rni printenv "$PLUGIN"
    [ "$status" -eq 1 ]
}
