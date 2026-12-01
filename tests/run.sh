#!/usr/bin/env bash
# Checks are single-quoted strings that check() evals later, so $vars are meant
# to expand then, not here; "~" in check names is display text.
# shellcheck disable=SC2016,SC2034,SC2088
# tests/run.sh: end-to-end checks for install.sh, run against a throwaway HOME.
# Safe to run anywhere: it never touches your real home folder.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export ALLOW_NON_MAC=1
# CI runners set these; unset, config and data paths follow the throwaway HOME.
unset XDG_CONFIG_HOME XDG_DATA_HOME
# No downloads by default; the public skills checks below set their own list.
export PUBLIC_SKILLS_CONF=/dev/null
pin="0123456789abcdef0123456789abcdef01234567"
fails=0
pass() { printf 'ok   %s\n' "$1"; }
fail() { printf 'FAIL %s\n' "$1"; fails=$((fails + 1)); }
check() { if eval "$2"; then pass "$1"; else fail "$1"; fi; }
fresh_home() { HOME="$(mktemp -d)"; export HOME; }
install() { "$REPO/install.sh" "$@" 2>&1; }
# Run with or without Claude Code on PATH, whatever this machine has installed.
NO_CLAUDE_PATH="$(tr ':' '\n' <<< "$PATH" | while read -r d; do [[ -x "$d/claude" ]] || printf '%s:' "$d"; done)"
NO_CLAUDE_PATH="${NO_CLAUDE_PATH%:}"
without_claude() { PATH="$NO_CLAUDE_PATH" "$@"; }
with_claude() {
  mkdir -p "$HOME/fake-bin" && printf '#!/bin/sh\n' > "$HOME/fake-bin/claude" && chmod +x "$HOME/fake-bin/claude"
  PATH="$HOME/fake-bin:$PATH" "$@"
}

# 1. Nothing runs unless named, and a typo is rejected instead of silently running nothing.
fresh_home
check "no steps named: refuses to run" '! install >/dev/null'
check "unknown step name is rejected" '! install skill >/dev/null'

# 2. A full dry run creates nothing at all in a fresh home.
fresh_home
read -r -a all_steps <<< "$("$REPO/install.sh" --list)"
PUBLIC_SKILLS_CONF="$REPO/agents/skills/public.conf" install --dry-run --yes "${all_steps[@]}" >/dev/null
created="$(find "$HOME" -mindepth 1 | head -3)"
check "dry run leaves an empty home empty" '[[ -z "$created" ]]'
[[ -z "$created" ]] || printf '     created:\n%s\n' "$created"

# 2b. Claude Code is only touched when named; -config skips the program install.
check "the old agents catch-all is gone" '! install agents >/dev/null'
out="$(install --dry-run skills agents-md claude-plugins claude-rules tmux)"
check "agent steps and tmux don't install Claude Code" '! grep -qE "==> Claude Code([^ ]|$)" <<< "$out"'
out="$(install --dry-run claude-code)"
check "naming claude-code does run it" 'grep -qE "==> Claude Code([^ ]|$)" <<< "$out"'
out="$(install --dry-run tmux-config)"
check "tmux-config writes config without installing tmux" 'grep -q "tmux config" <<< "$out" && ! grep -q "brew install tmux" <<< "$out"'

# 2b1. An app that's already on the Mac isn't installed again.
fresh_home
mkdir -p "$HOME/Applications/WezTerm.app"
out="$(install --dry-run wezterm)"
check "an app already in ~/Applications isn't installed again" 'grep -q "already installed: $HOME/Applications/WezTerm.app" <<< "$out" && ! grep -q "brew install --cask wezterm" <<< "$out"'
rm -rf "$HOME/Applications"

# 2b3. Shell color steps write their own rc blocks, and starship.toml is linked.
fresh_home
install starship-config zsh-plugins-config bat-config >/dev/null
check "starship-config links starship.toml" '[[ "$(readlink "$HOME/.config/starship.toml")" == "$REPO/software/starship/starship.toml" ]]'
check "shell color steps each add a block" '[[ $(grep -cE "^# >>> dev-setup (starship|zsh-plugins|bat) >>>$" "$HOME/.zshrc") == 3 ]]'
check "syntax highlighting loads after autosuggestions" '[[ $(grep -n zsh-autosuggestions.zsh "$HOME/.zshrc" | cut -d: -f1) -lt $(grep -n zsh-syntax-highlighting.zsh "$HOME/.zshrc" | cut -d: -f1) ]]'
check "the rc file still parses" 'if command -v zsh >/dev/null; then zsh -n "$HOME/.zshrc"; else bash -n "$HOME/.zshrc"; fi'

# 2b2. wezterm-config links the config into the repo; tmux-config installs the cheat sheet.
fresh_home
install wezterm-config tmux-config >/dev/null
check "wezterm-config links wezterm.lua to the repo" '[[ "$(readlink "$HOME/.config/wezterm/wezterm.lua")" == "$REPO/software/wezterm/wezterm.lua" ]]'
check "tmux-config installs the cheat sheet prefix ? opens" '[[ -f "$HOME/.config/tmux/cheatsheet.txt" ]] && grep -q "config/tmux/cheatsheet.txt" "$REPO/software/tmux/tmux.conf"'
out="$(install wezterm-config)"
check "wezterm-config re-run is a no-op" 'grep -q "Up to date: $HOME/.config/wezterm/wezterm.lua" <<< "$out"'

# 2b4. tclaude only goes where Claude Code is installed.
fresh_home
without_claude install tmux-config >/dev/null
check "tmux-config skips tclaude without Claude Code" '[[ ! -e "$HOME/.local/bin/tclaude" ]]'
with_claude install tmux-config >/dev/null
check "tmux-config installs tclaude with Claude Code" '[[ -x "$HOME/.local/bin/tclaude" ]]'

# 2c. The approved list: created with everything commented out, then read by --approved.
fresh_home
check "--approved without a list fails" '! install --approved >/dev/null'
install --init-approved >/dev/null
list="$HOME/.config/dev-setup/approved"
check "approved list approves nothing by default" '[[ -z "$(sed "s/#.*//" "$list" | tr -d "[:space:]")" ]]'
printf 'skills  # my skills\nclaude-rules\n' >> "$list"
out="$(install --dry-run --approved)"
check "--approved runs only the listed steps" 'grep -q "Agent skills" <<< "$out" && ! grep -q "==> tmux" <<< "$out"'

# 2d. make passes dry-run=true and the dry-run goal through, and runs nothing by default.
if command -v make >/dev/null; then
  out="$(make -s -C "$REPO" 2>&1)"
  check "make with no target installs nothing" '! grep -q "==>" <<< "$out"'
  out="$(make -s -C "$REPO" skills dry-run=true 2>&1)"
  check "make skills dry-run=true is a dry run" 'grep -q "DRY RUN" <<< "$out"'
  out="$(make -s -C "$REPO" dry-run skills 2>&1)"
  check "make dry-run skills is a dry run" 'grep -q "DRY RUN" <<< "$out"'
  out="$(make -s -C "$REPO" update dry-run=true 2>&1)"
  check "make update dry-run=true pulls nothing and installs the approved list as a dry run" \
    'grep -q "\[dry-run\] git pull" <<< "$out" && grep -q "DRY RUN" <<< "$out" && grep -q "Agent skills" <<< "$out"'
fi

# 2e. A step run by hand can be added to the approved list (here with --yes, since tests have no terminal).
fresh_home
install --yes claude-rules >/dev/null
check "hand-run step is added to the approved list" 'grep -qx "claude-rules" "$HOME/.config/dev-setup/approved"'
install --yes claude-rules >/dev/null
check "an approved step isn't added twice" '[[ "$(grep -cx "claude-rules" "$HOME/.config/dev-setup/approved")" == 1 ]]'
fresh_home
install claude-rules >/dev/null
check "without a terminal or --yes, nothing is approved" '[[ ! -e "$HOME/.config/dev-setup/approved" ]]'

# 2f. Public skills: pinned in public.conf, linked like mine, and pruned when removed.
bad_pins="$(grep -vE '^[[:space:]]*(#|$)' "$REPO/agents/skills/public.conf" \
  | awk -F'|' '{gsub(/[[:space:]]/, "", $2); if (length($2) != 40 || $2 !~ /^[0-9a-f]+$/) print}')"
check "every public skill is pinned to a full 40-char commit" '[[ -z "$bad_pins" ]]'
fresh_home
pub="$HOME/.local/share/dev-setup/public-skills"
mkdir -p "$pub/demo"; echo "# demo" > "$pub/demo/SKILL.md"; echo "example/demo@$pin" > "$pub/demo/.dev-setup-pin"
echo "example/demo | $pin | skills/demo | official" > "$HOME/public.conf"
out="$(PUBLIC_SKILLS_CONF="$HOME/public.conf" install skills)"
check "an already-downloaded public skill isn't downloaded again" 'grep -q "Up to date: demo" <<< "$out"'
check "public skill linked into ~/.claude/skills" '[[ "$(readlink "$HOME/.claude/skills/demo")" == "$pub/demo" ]]'
install skills >/dev/null
check "public skill removed from public.conf is unlinked" '[[ ! -L "$HOME/.claude/skills/demo" ]]'
echo "example/demo | abc123 | skills/demo | official" > "$HOME/public.conf"
check "a short commit in public.conf is rejected" '! PUBLIC_SKILLS_CONF="$HOME/public.conf" install skills >/dev/null'

# 2g. claude-rules turns i-have-adhd on for every session, from the downloaded skill.
mkdir -p "$pub/i-have-adhd"; printf -- '---\nname: i-have-adhd\n---\n# ADHD rules\n' > "$pub/i-have-adhd/SKILL.md"
install claude-rules >/dev/null
check "i-have-adhd rule installed without its frontmatter" \
  'grep -q "# ADHD rules" "$HOME/.claude/rules/i-have-adhd.md" && ! grep -q "name:" "$HOME/.claude/rules/i-have-adhd.md"'
rm "$HOME/.claude/rules/i-have-adhd.md"
ADHD_ALWAYS_ON=0 install claude-rules >/dev/null
check "ADHD_ALWAYS_ON=0 skips the i-have-adhd rule" '[[ ! -e "$HOME/.claude/rules/i-have-adhd.md" ]]'

# 3. A real skills and rules run links every skill and the global AGENTS.md.
fresh_home
mkdir -p "$HOME/.cursor"
with_claude install skills agents-md claude-rules >/dev/null
for s in "$REPO"/agents/skills/*/; do
  n="$(basename "$s")"
  check "skill $n linked into ~/.claude/skills" '[[ "$(readlink "$HOME/.claude/skills/$n")" == "$REPO/agents/skills/$n" ]]'
done
check "~/.claude/CLAUDE.md links to AGENTS.md" '[[ "$(readlink "$HOME/.claude/CLAUDE.md")" == "$REPO/agents/agents-md/AGENTS.md" ]]'
check "rules aren't also copied to ~/.claude/rules/dev-setup.md" '[[ ! -e "$HOME/.claude/rules/dev-setup.md" ]]'
check "Cursor gets an always-on copy of AGENTS.md" \
  'head -4 "$HOME/.cursor/rules/agents.mdc" | grep -qx "alwaysApply: true" && diff <(tail -n +5 "$HOME/.cursor/rules/agents.mdc") "$REPO/agents/agents-md/AGENTS.md" >/dev/null'
if ! command -v codex >/dev/null; then
  check "~/.codex isn't created without Codex" '[[ ! -e "$HOME/.codex" ]]'
fi
if ! command -v codex >/dev/null && ! command -v gemini >/dev/null; then
  check "~/.agents/skills not used without Codex or Gemini CLI" '[[ ! -e "$HOME/.agents/skills" ]]'
fi

# 4. Re-running changes nothing.
out="$(with_claude install skills agents-md claude-rules)"
check "second run changes nothing" '! grep -qE "Linked|Installed|Backing up|Removing|Moving" <<< "$out"'

# 5. Your own ~/.claude/CLAUDE.md is backed up, not lost, when the link replaces it.
rm "$HOME/.claude/CLAUDE.md"; echo "- my own rule" > "$HOME/.claude/CLAUDE.md"
out="$(with_claude install agents-md)"
check "own ~/.claude/CLAUDE.md is backed up and you're told" \
  'grep -rqs "my own rule" "$HOME/.dev-setup-backup" && grep -q "Copy any of your own lines" <<< "$out" && [[ -L "$HOME/.claude/CLAUDE.md" ]]'
rm -rf "$HOME/.dev-setup-backup"

# 5b. Without Claude Code there's no ~/.claude/CLAUDE.md, and an old link is removed.
without_claude install agents-md >/dev/null
check "without Claude Code, the CLAUDE.md link is removed" '[[ ! -e "$HOME/.claude/CLAUDE.md" && ! -L "$HOME/.claude/CLAUDE.md" ]]'
echo "- my own rule" > "$HOME/.claude/CLAUDE.md"
without_claude install agents-md >/dev/null
check "without Claude Code, your own CLAUDE.md is left alone" 'grep -q "my own rule" "$HOME/.claude/CLAUDE.md"'
rm "$HOME/.claude/CLAUDE.md"

# 6. Stale links are pruned; real folders and other links are not.
ln -s "$REPO/agents/skills/deleted-skill" "$HOME/.claude/skills/deleted-skill"
mkdir -p "$HOME/.claude/skills/my-own-skill" "$HOME/.agents/skills"
ln -s /tmp "$HOME/.claude/skills/other-link"
ln -s "$REPO/agents/skills/log-win" "$HOME/.agents/skills/log-win"
rm "$HOME/.claude/skills/leadership-tone"; ln -s "$REPO/skills/leadership-tone" "$HOME/.claude/skills/leadership-tone"
install skills >/dev/null
check "broken link to a deleted skill is removed" '[[ ! -L "$HOME/.claude/skills/deleted-skill" ]]'
check "link left in ~/.agents/skills by an old version is removed" '[[ ! -L "$HOME/.agents/skills/log-win" ]]'
check "link into the old top-level skills/ folder is moved to agents/skills/" \
  '[[ "$(readlink "$HOME/.claude/skills/leadership-tone")" == "$REPO/agents/skills/leadership-tone" && ! -e "$HOME/.dev-setup-backup" ]]'
check "your own skill folder is kept" '[[ -d "$HOME/.claude/skills/my-own-skill" ]]'
check "links that point elsewhere are kept" '[[ -L "$HOME/.claude/skills/other-link" ]]'

# 7. The old copy of the rules in ~/.claude/CLAUDE.md is moved out, if unedited.
if git -C "$REPO" cat-file -e 485b7c7 2>/dev/null; then
  fresh_home; mkdir -p "$HOME/.claude"
  git -C "$REPO" show 485b7c7:config/CLAUDE.md > "$HOME/.claude/CLAUDE.md"
  with_claude install agents-md >/dev/null
  check "old ~/.claude/CLAUDE.md is moved to the backup folder and replaced by the link" \
    '[[ -L "$HOME/.claude/CLAUDE.md" && -n "$(find "$HOME/.dev-setup-backup" -name CLAUDE.md)" ]]'
fi

# 7b. The old ~/.claude/rules/dev-setup.md copy is moved out, so rules don't load twice.
if git -C "$REPO" cat-file -e bdefcdc:agents/claude-rules/CLAUDE.md 2>/dev/null; then
  fresh_home; mkdir -p "$HOME/.claude/rules"
  git -C "$REPO" show bdefcdc:agents/claude-rules/CLAUDE.md > "$HOME/.claude/rules/dev-setup.md"
  install agents-md >/dev/null
  check "old ~/.claude/rules/dev-setup.md is moved to the backup folder" \
    '[[ ! -e "$HOME/.claude/rules/dev-setup.md" && -n "$(find "$HOME/.dev-setup-backup" -name dev-setup.md)" ]]'
fi

# 8. Symlinked dotfiles are never replaced or written through.
fresh_home; mkdir -p "$HOME/dotfiles"
echo "alias ll='ls -l'" > "$HOME/dotfiles/zshrc"; ln -s "$HOME/dotfiles/zshrc" "$HOME/.zshrc"
echo "set -g mouse off" > "$HOME/dotfiles/tmux"; ln -s "$HOME/dotfiles/tmux" "$HOME/.tmux.conf"
(source "$REPO/lib/common.sh"; write_rc_block 'export X=1'; install_file "$REPO/software/tmux/tmux.conf" "$HOME/.tmux.conf") >/dev/null 2>&1
check "symlinked ~/.zshrc stays a symlink" '[[ -L "$HOME/.zshrc" ]]'
check "dotfiles zshrc is unchanged" '[[ "$(cat "$HOME/dotfiles/zshrc")" == "alias ll='"'"'ls -l'"'"'" ]]'
check "dotfiles tmux.conf is unchanged" '[[ "$(cat "$HOME/dotfiles/tmux")" == "set -g mouse off" ]]'

# 9. A damaged block in ~/.zshrc stops the script instead of deleting lines.
fresh_home
printf 'a\n# >>> mac-setup >>>\nexport OLD=1\nkeep_me\n' > "$HOME/.zshrc"
before="$(cat "$HOME/.zshrc")"
(source "$REPO/lib/common.sh"; write_rc_block 'export X=1') >/dev/null 2>&1; rc=$?
check "damaged block: script stops" '[[ $rc -ne 0 ]]'
check "damaged block: ~/.zshrc unchanged" '[[ "$(cat "$HOME/.zshrc")" == "$before" ]]'

# 10. A healthy block is replaced in place, and file permissions are kept.
printf 'a\n# >>> mac-setup >>>\nexport OLD=1\n# <<< mac-setup <<<\nb\n' > "$HOME/.zshrc"; chmod 644 "$HOME/.zshrc"
(source "$REPO/lib/common.sh"; write_rc_block 'export X=1') >/dev/null 2>&1
check "block replaced" 'grep -q "export X=1" "$HOME/.zshrc" && ! grep -q OLD "$HOME/.zshrc" && grep -qx b "$HOME/.zshrc"'
check "rc file permissions kept" '[[ "$(ls -l "$HOME/.zshrc" | cut -c1-10)" == "-rw-r--r--" ]]'

# 10b. Named blocks (one per step) don't overwrite each other.
(source "$REPO/lib/common.sh"; write_rc_block 'export A=1' one; write_rc_block 'export B=2' two; write_rc_block 'export A=3' one) >/dev/null 2>&1
check "named blocks coexist and update in place" \
  'grep -q "export A=3" "$HOME/.zshrc" && grep -q "export B=2" "$HOME/.zshrc" && ! grep -q "export A=1" "$HOME/.zshrc" && grep -q "export X=1" "$HOME/.zshrc"'

# 11. Every third-party plugin is pinned to a full commit SHA.
check "marketplace pins are full 40-char SHAs" \
  'python3 -c "import json,re,sys; m=json.load(open(\"$REPO/.claude-plugin/marketplace.json\")); sys.exit(not all(re.fullmatch(\"[0-9a-f]{40}\", p[\"source\"].get(\"sha\",\"\")) for p in m[\"plugins\"]))"'

# 12. repo-rules links listed rules into listed repos as Cursor .mdc files and keeps them out of git.
for f in "$REPO"/agents/repo-rules/*.md; do
  check "$(basename "$f") has the frontmatter Cursor needs" \
    '[[ "$(head -1 "$f")" == "---" ]] && grep -q "^description: " "$f" && grep -qx "alwaysApply: true" "$f"'
done
fresh_home
out="$(install repo-rules)"
check "repo-rules without a list says so and creates nothing" \
  'grep -q "No repo list" <<< "$out" && [[ -z "$(find "$HOME" -mindepth 1 | head -1)" ]]'
git init -q "$HOME/infra"
mkdir -p "$HOME/private" "$HOME/.config/dev-setup"
printf -- '---\ndescription: private\nalwaysApply: true\n---\n# private rule\n' > "$HOME/private/team.md"
{
  echo "# repo  rules"
  echo "~/infra  terraform.md aws.md terrateam.md  $HOME/private/team.md  # all four"
  echo "$HOME/missing  terraform.md"
  echo "~/infra  no-such-rule.md"
  echo "~/infra"
} > "$HOME/.config/dev-setup/repo-rules"
out="$(install repo-rules)"
rules_dir="$HOME/infra/.cursor/rules"
for r in terraform aws terrateam; do
  check "repo-rules links $r.md into the repo as $r.mdc" '[[ "$(readlink "$rules_dir/$r.mdc")" == "$REPO/agents/repo-rules/$r.md" ]]'
done
check "repo-rules links a private rule given by full path" '[[ "$(readlink "$rules_dir/team.mdc")" == "$HOME/private/team.md" ]]'
check "linked rules stay out of git status" '[[ -z "$(git -C "$HOME/infra" status --porcelain)" ]]'
check "a path that isn't a git repo is skipped with a warning" 'grep -q "Skipping $HOME/missing: not a git repo" <<< "$out"'
check "an unknown rule is skipped with a warning" 'grep -q "Skipping no-such-rule.md" <<< "$out"'
check "a repo with no rules is skipped with a warning" 'grep -q "no rules listed" <<< "$out"'
out="$(install repo-rules)"
check "repo-rules re-run changes nothing" '! grep -qE "Linked|Backing up|Excluded" <<< "$out"'
rm "$rules_dir/terraform.mdc"; echo "# my own rule" > "$rules_dir/terraform.mdc"
install repo-rules >/dev/null
check "a real file where a link goes is backed up outside the repo, then linked" \
  '[[ -L "$rules_dir/terraform.mdc" ]] && grep -rqs "my own rule" "$HOME/.dev-setup-backup" && [[ -z "$(git -C "$HOME/infra" status --porcelain)" ]]'

echo
if (( fails )); then echo "$fails check(s) failed"; exit 1; fi
echo "All checks passed"
