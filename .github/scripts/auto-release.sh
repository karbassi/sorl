#!/usr/bin/env bash
set -euo pipefail

attempts=${AUTO_RELEASE_ATTEMPTS:-5}
retry_delay=${AUTO_RELEASE_RETRY_DELAY:-5}

release_notes() {
  tr -d '\r' \
    | awk '
        tolower($0) ~ /^##[[:space:]]+release notes[[:space:]]*$/ { on = 1; next }
        on && /^#/ { exit }
        on && /Generated with \[Claude Code\]/ { exit }
        on { print }
      ' \
    | sed '/<!--/,/-->/d' \
    | sed -E '/^[[:space:]]*$/d; /^[[:space:]]*[-*][[:space:]]*$/d' \
    | sed -E 's/^[[:space:]]*[-*][[:space:]]+/- /; /^- /!s/^[[:space:]]*/- /; s/^/  /'
}

release_once() {
  last=$(git tag -l 'v*' | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' | sort -V | tail -n 1 || true)
  if [[ -n "$last" ]]; then
    range="$last..HEAD"
  else
    range="HEAD"
  fi
  echo "Last release: ${last:-none}"

  mapfile -t prs < <(git log --first-parent --merges --format=%s "$range" \
    | sed -nE 's/^Merge pull request #([0-9]+) from .*/\1/p')
  if [[ -z "$last" ]] || ! git merge-base --is-ancestor "$EVENT_SHA" "$last" 2>/dev/null; then
    prs+=("$EVENT_PR")
  fi
  mapfile -t prs < <(printf '%s\n' "${prs[@]}" | sed '/^$/d' | sort -n -u)

  bump=0
  entries=""
  for pr in "${prs[@]}"; do
    json=$(gh pr view "$pr" --repo "$REPO" --json title,url,labels,mergedAt,body)
    if [[ $(jq -r '.mergedAt // ""' <<<"$json") == "" ]]; then
      continue
    fi
    labels=$(jq -r '.labels[].name' <<<"$json")
    if grep -qx 'skip-release' <<<"$labels"; then
      echo "#$pr: skip-release"
      continue
    fi
    if grep -qx 'major' <<<"$labels"; then
      level=3
    elif grep -qx 'patch' <<<"$labels"; then
      level=1
    else
      level=2
    fi
    if (( level > bump )); then bump=$level; fi
    title=$(jq -r '.title' <<<"$json")
    url=$(jq -r '.url' <<<"$json")
    echo "#$pr: level $level, $title"
    entries+="- ${title} ([#${pr}](${url}))"$'\n'
    notes=$(jq -r '.body // ""' <<<"$json" | release_notes)
    if [[ -n "$notes" ]]; then
      entries+="$notes"$'\n'
    fi
  done

  tag=""
  if (( bump == 0 )); then
    echo "Nothing to release."
    return 0
  fi

  IFS=. read -r major minor patch <<<"${last#v}"
  major=${major:-0} minor=${minor:-0} patch=${patch:-0}
  case $bump in
    3) major=$((major + 1)); minor=0; patch=0 ;;
    2) minor=$((minor + 1)); patch=0 ;;
    1) patch=$((patch + 1)) ;;
  esac
  tag="v$major.$minor.$patch"
  if git rev-parse -q --verify "refs/tags/$tag" >/dev/null; then
    echo "::error::$tag already exists"
    exit 1
  fi
  echo "Releasing $tag"

  if [[ ! -f CHANGELOG.md ]]; then
    printf '# Changelog\n\n' > CHANGELOG.md
  fi

  untagged=""
  while read -r v; do
    if ! git rev-parse -q --verify "refs/tags/$v" >/dev/null; then
      echo "::warning::Dropping CHANGELOG section $v: it has no tag, so its PRs are released again in $tag"
      untagged+=" $v "
    fi
  done < <(sed -nE 's/^## \[(v[0-9]+\.[0-9]+\.[0-9]+)\].*/\1/p' CHANGELOG.md | sort -u)

  section="## [$tag](https://github.com/$REPO/releases/tag/$tag) - $(date -u +%Y-%m-%d)"$'\n\n'"$entries"
  SECTION="$section" UNTAGGED="$untagged" awk '
    /^## / {
      v = $0; sub(/^## \[/, "", v); sub(/\].*/, "", v)
      skip = index(ENVIRON["UNTAGGED"], " " v " ") > 0
      if (!done) { printf "%s\n", ENVIRON["SECTION"]; done = 1 }
    }
    !skip { print }
    END { if (!done) printf "\n%s", ENVIRON["SECTION"] }
  ' CHANGELOG.md > CHANGELOG.md.new
  mv CHANGELOG.md.new CHANGELOG.md
  git --no-pager diff CHANGELOG.md

  git add CHANGELOG.md
  git commit -q -m "Release $tag [skip ci]"
  git tag -a "$tag" -m "$tag"
}

git config user.name "github-actions[bot]"
git config user.email "41898282+github-actions[bot]@users.noreply.github.com"

for (( attempt = 1; attempt <= attempts; attempt++ )); do
  git fetch -q --force origin main '+refs/tags/*:refs/tags/*'
  git reset -q --hard origin/main

  release_once
  if [[ -z "$tag" ]]; then
    exit 0
  fi

  if git push --atomic origin HEAD:main "refs/tags/$tag"; then
    echo "tag=$tag" >> "$GITHUB_OUTPUT"
    exit 0
  fi

  ours=$(git rev-parse "refs/tags/$tag")
  if [[ $(git ls-remote origin "refs/tags/$tag" | cut -f1) == "$ours" ]]; then
    echo "Push of $tag landed despite the error"
    echo "tag=$tag" >> "$GITHUB_OUTPUT"
    exit 0
  fi

  echo "::warning::Push of $tag rejected (attempt $attempt of $attempts); starting over from the new main"
  git tag -d "$tag" >/dev/null
  sleep $(( retry_delay * attempt ))
done

echo "::error::Couldn't push a release after $attempts attempts"
exit 1
