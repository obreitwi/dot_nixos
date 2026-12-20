# Update the pins of the pi extensions (modules/home/pi-coding-agent/pi-extensions): the npm packages to their
# latest version, the themes to the head of the default branch. With PKG@VERSION arguments
# only these packages change and the themes stay.
# Run in the repository. Nothing runs install scripts. Review the diff before the commit.
set -Eeuo pipefail

dir="$(git rev-parse --show-toplevel)/modules/home/pi-coding-agent/pi-extensions"
[ -f "$dir/package.json" ] || { echo "update-pi-extensions: $dir/package.json not found" >&2; exit 1; }

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
cp "$dir/package.json" "$dir/package-lock.json" "$dir/.npmrc" "$work/"

if [ $# -gt 0 ]; then
  specs=("$@")
else
  mapfile -t specs < <(jq -r '.dependencies | keys[] + "@latest"' "$work/package.json")
fi
(cd "$work" && npm install --package-lock-only --ignore-scripts --no-audit --no-fund "${specs[@]}")

# pi provides these packages itself: a copy would break its module map
if jq -e '.packages | keys[] | select(startswith("node_modules/@earendil-works/"))' "$work/package-lock.json" >/dev/null; then
  echo "update-pi-extensions: the lock contains @earendil-works/pi-* packages (peer dependencies must stay omitted)" >&2
  exit 1
fi
if jq -e '.dependencies[] | select(test("^[~^]|latest|\\*"))' "$work/package.json" >/dev/null; then
  echo "update-pi-extensions: package.json has a version that is not exact" >&2
  exit 1
fi

cp "$work/package.json" "$work/package-lock.json" "$dir/"

# a targeted update leaves the themes alone
if [ $# -eq 0 ]; then
  repo="$(jq -r '"https://github.com/\(.owner)/\(.repo)"' "$dir/themes.json")"
  rev="$(git ls-remote "$repo" HEAD | cut -f1)"
  hash="$(nix flake prefetch "$(jq -r '"github:\(.owner)/\(.repo)"' "$dir/themes.json")/$rev" --json | jq -r .hash)"
  jq --arg rev "$rev" --arg hash "$hash" '.rev = $rev | .hash = $hash' "$dir/themes.json" >"$work/themes.json"
  cp "$work/themes.json" "$dir/themes.json"
fi

echo "Pins updated. Review the diff (lock file and upstream changes) before the commit:"
git -C "$dir" diff --stat -- .
