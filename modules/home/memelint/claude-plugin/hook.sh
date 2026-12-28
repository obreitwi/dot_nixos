# PostToolUse hook of claude (Edit, Write): reports the memelint findings in the text that claude has just written.
# Findings in old text are not reported. In doubt the hook is silent: exit 0 without output.

input="$(cat)"

file="$(jq -r '.tool_input.file_path // empty' <<<"$input")"
[ -f "$file" ] || exit 0

# only files of the project; both paths without symlinks
project="${CLAUDE_PROJECT_DIR:-$(jq -r '.cwd // empty' <<<"$input")}"
[ -d "$project" ] || exit 0
project="$(realpath "$project")"
file="$(realpath "$file")"
case "$file" in
  "${project%/}"/*) ;;
  *) exit 0 ;;
esac

# from the project directory, for its memelint.toml. memelint also fails if it has findings.
cd "$project"
findings="$(memelint check "./${file#"${project%/}"/}" 2>/dev/null || true)"

jq --arg findings "$findings" --arg file "$file" '
  # the word or text at the start of a message: "'\''don'\''t'\'' is a contraction; ..."
  def quoted: (capture("^'\''(?<word>.+?)'\'' ") | .word) // null;
  def has_word($word):
    ($word | gsub("(?<c>[^\\w\\s])"; "\\\(.c)")) as $re | test("(?<!\\w)" + $re + "(?!\\w)"; "i");

  (.tool_response | objects // {}) as $response
  # added: the numbers of the new lines of a hunk, removed: its old text
  | [ $response.structuredPatch[]?
      | { removed: ([.lines[] | select(startswith("-")) | .[1:]] | join("\n")),
          added: (reduce .lines[] as $line ({number: .newStart, added: []};
            if $line | startswith("+") then .added += [.number] | .number += 1
            elif $line | startswith(" ") then .number += 1
            else . end) | .added) }
    ] as $hunks
  | [ $findings | split("\n")[]
      | capture("^.*?:(?<line>[0-9]+):(?<column>[0-9]+): (?<severity>error|warning): (?<message>.*)$")
      | (.line | tonumber) as $line
      | (.message | quoted) as $word
      | select(
          $response.type == "create"
          or any($hunks[];
            .removed as $removed
            | any(.added[]; . == $line)
              # old text on a line that claude has changed
              and ($word == null or ($removed | has_word($word) | not))))
      | "\(.line):\(.column): \(.severity): \(.message)"
    ] as $new
  | if $new == [] then empty else
      { hookSpecificOutput: {
          hookEventName: "PostToolUse",
          additionalContext: (
            "memelint (Simplified Technical English) has findings in the text you have just written in \($file):\n"
            + ($new[:20] | join("\n"))
            + (if ($new | length) > 20 then "\n... and \(($new | length) - 20) more" else "" end)
            + "\nFix only these findings. Leave older text in the file as it is, unless the user asks for it. "
            + "Do not run `memelint check --fix`: it changes the whole file.")
      } }
    end
' <<<"$input"
