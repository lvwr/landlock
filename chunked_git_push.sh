#!/usr/bin/env bash
set -euo pipefail

# Incrementally add and push repository contents in <= ~2GB chunks.
# Creates/resumes an orphan branch 'chunked-import'. Each commit is a batch.
# Usage:
#   git remote add origin <url>
#   ./chunked_git_push.sh origin
# Optional env vars:
#   TARGET_BYTES=1900000000 LIMIT_BYTES=2000000000 ./chunked_git_push.sh origin
# Resume: rerun after interruption; already committed files are skipped.

REMOTE_NAME="${1:-origin}"
BRANCH_NAME="chunked-import"
LIMIT_BYTES="${LIMIT_BYTES:-2000000000}"      # Hard upper bound (unused except for reference)
TARGET_BYTES="${TARGET_BYTES:-1900000000}"    # Max raw batch size before commit/push

if ! git remote | grep -qx "${REMOTE_NAME}"; then
  echo "Remote '${REMOTE_NAME}' not found. Add it first: git remote add ${REMOTE_NAME} <url>" >&2
  exit 1
fi

# Require clean working tree (avoid mixing unrelated changes)
if ! git diff --quiet || ! git diff --cached --quiet; then
  echo "Working tree or index not clean. Commit/stash changes first." >&2
  exit 1
fi

current_branch="$(git rev-parse --abbrev-ref HEAD)"
if [ "${current_branch}" != "${BRANCH_NAME}" ]; then
  if git show-ref --verify --quiet "refs/heads/${BRANCH_NAME}"; then
    echo "Checking out existing branch '${BRANCH_NAME}'" >&2
    git checkout "${BRANCH_NAME}"
  else
    echo "Creating orphan branch '${BRANCH_NAME}'" >&2
    git checkout --orphan "${BRANCH_NAME}"
    git reset --hard
  fi
fi

# Collect file list. If index empty (fresh orphan), list all non-.git files.
if [ -z "$(git ls-files)" ]; then
  echo "No tracked files detected; scanning working tree." >&2
  mapfile -t ALL_FILES < <(find . -type f ! -path './.git/*' -printf '%P\n' | LC_ALL=C sort)
else
  echo "Using tracked file list from index." >&2
  mapfile -t ALL_FILES < <(git ls-files | LC_ALL=C sort)
fi

if [ "${#ALL_FILES[@]}" -eq 0 ]; then
  echo "No files found to process." >&2
  exit 0
fi

last_msg="$(git log -1 --pretty=%s 2>/dev/null || true)"
if [[ "${last_msg}" =~ ^Chunk\ ([0-9]+)$ ]]; then
  CHUNK_NUM="${BASH_REMATCH[1]}"
else
  CHUNK_NUM=0
fi

declare -A committed
if [ "${CHUNK_NUM}" -gt 0 ]; then
  echo "Resume detected (last chunk ${CHUNK_NUM}); building committed file set." >&2
  while IFS=$'\n' read -r path; do
    [ -n "$path" ] && committed["$path"]=1
  done < <(git ls-tree -r --name-only HEAD)
fi

BATCH=()
BATCH_SIZE=0

commit_batch() {
  local list=("${BATCH[@]}")
  [ "${#list[@]}" -eq 0 ] && return
  CHUNK_NUM=$((CHUNK_NUM + 1))
  echo "Committing chunk ${CHUNK_NUM} with ${#list[@]} files, size=${BATCH_SIZE} bytes" >&2
  git add -- "${list[@]}"
  git commit -m "Chunk ${CHUNK_NUM}" >/dev/null
  echo "Pushing chunk ${CHUNK_NUM}" >&2
  if [ "${CHUNK_NUM}" -eq 1 ]; then
    git push -u "${REMOTE_NAME}" "${BRANCH_NAME}"
  else
    git push "${REMOTE_NAME}" "${BRANCH_NAME}"
  fi
  BATCH=()
  BATCH_SIZE=0
}

for f in "${ALL_FILES[@]}"; do
  if [[ -n "${committed[$f]:-}" ]]; then
    continue
  fi
  if [ ! -f "$f" ]; then
    continue
  fi
  size=$(stat -c '%s' "$f")
  if [ "${size}" -gt "${TARGET_BYTES}" ]; then
    echo "ERROR: Single file '$f' size ${size} exceeds TARGET_BYTES ${TARGET_BYTES}. Adjust limit or handle separately." >&2
    exit 1
  fi
  if [ $((BATCH_SIZE + size)) -gt "${TARGET_BYTES}" ]; then
    commit_batch
  fi
  BATCH+=("$f")
  BATCH_SIZE=$((BATCH_SIZE + size))
done

commit_batch

echo "All chunks pushed. Total chunks: ${CHUNK_NUM}" >&2
echo "Remote: ${REMOTE_NAME} Branch: ${BRANCH_NAME}" >&2

echo "Tagging completion (chunked-import-complete)" >&2
git tag -f chunked-import-complete
git push --force "${REMOTE_NAME}" refs/tags/chunked-import-complete

echo "Done." >&2
