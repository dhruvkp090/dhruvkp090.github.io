#!/usr/bin/env bash
# Publish this folder to https://dhruvkp090.github.io
#
#   ./deploy.sh "what changed"       shows the changes, asks, then publishes
#   ./deploy.sh -y "what changed"    publishes without asking
#
# Pushes as the dhruvkp090 login saved in `gh`, because the SSH keys on this
# Mac belong to dhruv-loopsio, which can't write to this repo. Your active gh
# account and git settings are left alone.
set -euo pipefail
cd "$(dirname "$0")"

ACCOUNT=dhruvkp090
REPO=dhruvkp090/dhruvkp090.github.io
BRANCH=master
SITE=https://dhruvkp090.github.io

die() { echo "Stopped: $*" >&2; exit 1; }

yes=false
if [ "${1:-}" = "-y" ]; then yes=true; shift; fi
message="${1:-}"

command -v gh >/dev/null || die "gh is not installed. Run: brew install gh"
GH_TOKEN=$(gh auth token --user "$ACCOUNT" 2>/dev/null) ||
  die "gh is not logged in as $ACCOUNT. Run: gh auth login"
export GH_TOKEN

[ "$(git branch --show-current)" = "$BRANCH" ] || die "switch to $BRANCH first."

# A missing script or stylesheet gives a blank page, so check before publishing.
for file in $(grep -oE '(src|href)="/static/[^"]+"' index.html | cut -d'"' -f2); do
  [ -f ".$file" ] || die "index.html needs $file, which is missing."
done

# Use the dhruvkp090 login for this command only. The token is never saved.
git_as_owner() {
  git -c credential.helper= \
      -c credential.helper='!f() { echo "username=x-access-token"; echo "password=$GH_TOKEN"; }; f' \
      "$@"
}

git_as_owner fetch -q "https://github.com/$REPO.git" \
  "+refs/heads/$BRANCH:refs/remotes/origin/$BRANCH"
git merge-base --is-ancestor "origin/$BRANCH" HEAD ||
  die "GitHub has commits you don't have. Run: git pull --rebase"

changes=$(git status --short)
unpushed=$(git log --oneline "origin/$BRANCH..HEAD")
if [ -z "$changes" ] && [ -z "$unpushed" ]; then
  echo "Nothing to publish."
  exit 0
fi
if [ -n "$changes" ] && [ -z "$message" ]; then
  die "add a message, like: ./deploy.sh \"fix typo\""
fi

echo "This will go live on $SITE:"
[ -z "$unpushed" ] || echo "$unpushed"
[ -z "$changes" ] || echo "$changes"
if ! $yes; then
  read -r -p "Publish? [y/N] " answer
  case "$answer" in y|Y) ;; *) die "nothing was published." ;; esac
fi

if [ -n "$changes" ]; then
  git add -A
  git commit -q -m "$message"
fi
git_as_owner push -q "https://github.com/$REPO.git" "HEAD:$BRANCH"
git update-ref "refs/remotes/origin/$BRANCH" HEAD

commit=$(git rev-parse HEAD)
echo "Pushed ${commit:0:7}. Waiting for GitHub Pages..."
for _ in $(seq 60); do
  status=$(gh api "repos/$REPO/pages/builds/latest" \
    --jq 'select(.commit == "'"$commit"'") | .status' 2>/dev/null || true)
  case "$status" in
    built) echo "Live: $SITE (refresh in up to 10 minutes if you see the old page)"; exit 0 ;;
    errored) die "GitHub Pages could not build it. See https://github.com/$REPO/actions" ;;
  esac
  sleep 5
done
die "pushed, but GitHub Pages has not finished after 5 minutes. See https://github.com/$REPO/actions"
