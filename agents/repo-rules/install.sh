# shellcheck shell=bash
say "Repo rules"

# Rules for one domain (Terraform, AWS, Terrateam) as plain markdown, linked
# into the repos you list and kept out of their git. Which repo gets which rules
# is personal and can name an employer, so the list lives outside this repo:
#   <repo path>  <rule> [<rule> ...]
# A rule is a .md file in agents/repo-rules/ (terraform.md) or the full path to
# a private .md kept outside this repo. Cursor only reads .mdc files in
# .cursor/rules/, so each repo gets a <name>.mdc link to the .md; the .md's
# frontmatter is what turns it on in Cursor. Links, so a git pull updates them.
conf="${REPO_RULES_CONF:-${XDG_CONFIG_HOME:-$HOME/.config}/dev-setup/repo-rules}"

# exclude_locally REPO PATTERN: add PATTERN to the repo's info/exclude, which
# its worktrees share, so the link never shows up in git status or a commit.
exclude_locally() {
  local repo="$1" pattern="$2" exclude
  exclude="$(git -C "$repo" rev-parse --path-format=absolute --git-common-dir)/info/exclude"
  grep -qxF -- "$pattern" "$exclude" 2>/dev/null && return 0
  if [[ "$DRY_RUN" == "1" ]]; then
    info "[dry-run] add $pattern to $exclude"
  else
    mkdir -p "$(dirname "$exclude")"
    printf '%s\n' "$pattern" >> "$exclude"
    info "Excluded $pattern in $exclude"
  fi
}

if [[ ! -f "$conf" ]]; then
  info "No repo list at $conf, so no repo gets rules."
  info "Add a line per repo, for example: ~/src/infra  terraform.md aws.md terrateam.md"
else
  while IFS= read -r line || [[ -n "$line" ]]; do
    line="${line%%#*}"
    read -r -a fields <<< "$line"
    [[ ${#fields[@]} -eq 0 ]] && continue
    repo="${fields[0]/#\~/$HOME}"
    if [[ ${#fields[@]} -lt 2 ]]; then
      warn "Skipping $repo: no rules listed for it in $conf"
      continue
    fi
    if ! git -C "$repo" rev-parse --git-dir >/dev/null 2>&1; then
      warn "Skipping $repo: not a git repo"
      continue
    fi
    for rule in "${fields[@]:1}"; do
      case "$rule" in
        */*) src="${rule/#\~/$HOME}" ;;
        *) src="$STEP_DIR/$rule" ;;
      esac
      if [[ "$src" != *.md || ! -f "$src" ]]; then
        warn "Skipping $rule for $repo: no .md file at $src"
        continue
      fi
      name="$(basename "$src" .md)"
      link_path "$src" "$repo/.cursor/rules/$name.mdc"
      exclude_locally "$repo" ".cursor/rules/$name.mdc"
    done
  done < "$conf"
fi
