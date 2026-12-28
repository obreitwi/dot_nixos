# Create a long-lived Claude subscription token and save it for agent-container.

set -Eeuo pipefail
shopt -s inherit_errexit

# read by agent-container (claude_token_file)
token_file="$HOME/.config/agent-container/claude-oauth-token"

die() {
  echo "claude-setup-token: $*" >&2
  exit 1
}

case "${1:-}" in
  "") ;;
  -h | --help)
    cat <<EOF
Usage: claude-setup-token

Runs 'claude setup-token' (opens the browser), asks for the printed token and
saves it, readable only by you, in
  $token_file
where 'agent-container claude' reads it. Asks before replacing an existing token.
EOF
    exit 0
    ;;
  *) die "unknown argument '$1' (see --help)" ;;
esac

[ -t 0 ] || die "needs a terminal"
command -v claude >/dev/null || die "claude not found in PATH"
[ ! -d "$token_file" ] || die "$token_file is a directory"

# ask first, so that no token is created in vain
if [ -e "$token_file" ] || [ -L "$token_file" ]; then
  read -rp "$token_file already exists. Overwrite it? [y/N] " answer || answer=""
  case "$answer" in
    [yY] | [yY][eE][sS]) ;;
    *) die "aborted, the existing token is unchanged" ;;
  esac
fi

claude setup-token || die "'claude setup-token' failed, nothing saved"

# Read by character: a token copied from a narrow terminal may contain line breaks, and in the line mode of the
# terminal, the text after the last one would be invisible (and thus lost) until Enter is pressed.
tmp=""
tty_state="$(stty -g)"
trap 'stty "$tty_state"; [ -z "$tmp" ] || rm -f "$tmp"' EXIT
echo
stty -icanon -echo # before the prompt, so that nothing of the paste is shown
printf 'Paste the token (input is hidden) and press Enter: '
token=""
while IFS= read -rN1 char; do
  case "$char" in
    $'\n')
      # Enter, unless the paste goes on after this line break
      IFS= read -rN1 -t 0.3 char || break
      token+="$char"
      ;;
    $'\x04') break ;; # Ctrl-D
    *) token+="$char" ;;
  esac
done
stty "$tty_state"
echo
token="${token//[[:space:]]/}"

[ -n "$token" ] || die "no token given, nothing saved"
[[ "$token" =~ ^sk-ant-oat[A-Za-z0-9_-]+$ ]] || die "this is not a token of 'claude setup-token' (sk-ant-oat...), nothing saved"

# private from the start, and moved into place so that an existing token is only replaced by a complete one
umask 077
mkdir -p "$(dirname "$token_file")"
tmp="$(mktemp "$token_file.XXXXXX")"
printf '%s\n' "$token" >"$tmp"
mv -f "$tmp" "$token_file"
tmp=""

echo "Saved in $token_file. 'agent-container claude' now uses the subscription."
if [ -n "${CLAUDE_CODE_OAUTH_TOKEN:-}" ]; then
  echo "Note: CLAUDE_CODE_OAUTH_TOKEN is set and takes precedence over this file." >&2
fi
case "${CLAUDE_CODE_USE_BEDROCK:-}" in
  1 | true | yes | on) echo "Note: CLAUDE_CODE_USE_BEDROCK is set, so agent-container still uses Bedrock." >&2 ;;
esac
