# Tests for mantra.sh. Runs under both bash and zsh; use tests/run.sh.
# Usage: <shell> tests/test_mantra.sh <on|off|posix>
#   on/off: whether the shell expands variables in the prompt
#           (promptvars in bash, promptsubst in zsh).
#   posix:  bash only. POSIX mode with promptvars off, where bash still
#           expands variables in the prompt.
# All state lives in a fresh temporary directory, removed again at the end.
# Nothing in $HOME is touched.

MODE="${1:-on}"

# The tests ask bash to render the prompt with ${var@P}, which needs bash 4.4.
if [[ -z "$ZSH_VERSION" ]] &&
   (( BASH_VERSINFO[0] < 4 || (BASH_VERSINFO[0] == 4 && BASH_VERSINFO[1] < 4) )); then
    echo "bash $BASH_VERSION is too old for these tests (4.4 needed), skipping"
    exit 0
fi
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TEST_TMP="$(mktemp -d "${TMPDIR:-/tmp}/mantra-test.XXXXXX")"
if [[ -z "$TEST_TMP" || ! -d "$TEST_TMP" ]]; then
    echo "cannot create a temporary directory, not running tests" >&2
    exit 1
fi
# Remove the temporary directory created above, and nothing else, on exit.
trap 'rm -rf -- "$TEST_TMP"' EXIT
ESC=$'\e'
SOH=$'\001'
STX=$'\002'
FAILED=0

if [[ -n "$ZSH_VERSION" ]]; then
    SHELL_NAME="zsh"
    if [[ "$MODE" == "on" ]]; then setopt promptsubst; else unsetopt promptsubst; fi
    hook() { _mantra_precmd; }
else
    SHELL_NAME="bash"
    if [[ "$MODE" == "on" ]]; then shopt -s promptvars; else shopt -u promptvars; fi
    if [[ "$MODE" == "posix" ]]; then set -o posix; fi
    hook() { _mantra_prompt; }
fi

# Start a test from a clean slate: new state files, plain prompt, default config.
fresh() {
    STATE_DIR="$(mktemp -d "$TEST_TMP/state.XXXXXX")"
    if [[ -z "$STATE_DIR" || ! -d "$STATE_DIR" ]]; then
        echo "cannot create a temporary directory, stopping tests" >&2
        exit 1
    fi
    MANTRA_IDX="$STATE_DIR/idx"
    MANTRA_CYC="$STATE_DIR/cyc"
    MANTRA=(foo bar baz)
    unset COLORS MANTRA_ITALIC
    MANTRA_MODE=rhythmic
    MANTRA_PAUSE=1
    PS1='> '
}

load() {
    source "$ROOT/mantra.sh"
}

# Print the prompt as the shell would display it, with color codes removed.
shown() {
    local out
    if [[ -n "$ZSH_VERSION" ]]; then
        eval 'out="${(%%)PS1}"'
    else
        eval 'out="${PS1@P}"'
    fi
    printf '%s' "$out" | sed -E "s/${ESC}\\[[0-9;]*m//g; s/[${SOH}${STX}]//g"
}

# Print only the part of the prompt that the shell counts as taking up space,
# i.e. with everything marked zero-width removed before display.
counted() {
    local out
    if [[ -n "$ZSH_VERSION" ]]; then
        out="$(printf '%s' "$PS1" | sed -E 's/%\{([^%]|%[^}])*%\}//g')"
        eval 'out="${(%%)out}"'
        printf '%s' "$out"
    else
        out="$(printf '%s' "$PS1" | sed -E 's/\\\[([^\\]|\\[^]])*\\\]//g')"
        eval 'out="${out@P}"'
        printf '%s' "$out"
    fi
}

check() {
    local name="$1" got="$2" want="$3"
    if [[ "$got" == "$want" ]]; then
        echo "  ok: $name"
    else
        echo "  FAIL: $name"
        echo "    want: $want"
        echo "    got:  $got"
        FAILED=1
    fi
}

echo "$SHELL_NAME, prompt variable expansion $MODE"

# --- words, counter, colors and pause come in the documented order
fresh; load
got=""
for i in 1 2 3 4 5 6 7 8 9 10; do
    hook
    got="${got}[$(shown)]"
done
check "cycle order and rhythmic pause" "$got" \
    "[foo > ][bar > ][baz > ][1❤ > ][foo > ][bar > ][baz > ][2❤ > ][> ][foo > ]"

# --- the text counts toward the prompt width; only color codes are zero-width
fresh; load; hook
check "word is counted in prompt width" "$(counted)" "foo > "
case "$PS1" in
    *"${ESC}["*|*'\e['*) echo "  ok: prompt contains a color code" ;;
    *) echo "  FAIL: prompt contains no color code"; FAILED=1 ;;
esac

# --- carriage returns in the state files are ignored
fresh
printf '1\r\n' > "$MANTRA_IDX"
printf '0\r\n' > "$MANTRA_CYC"
load; hook
check "carriage returns in state files" "$(shown)" "bar > "

# --- a damaged state file is treated as 0 and never run as code
fresh
printf '%s\n' "x[\$(touch $STATE_DIR/pwned)]" > "$MANTRA_IDX"
echo 0 > "$MANTRA_CYC"
load; hook
check "damaged state file falls back to first word" "$(shown)" "foo > "
if [[ -e "$STATE_DIR/pwned" ]]; then
    echo "  FAIL: state file content was executed"; FAILED=1
else
    echo "  ok: state file content is not executed"
fi

# --- prompt changes made by other tools after sourcing are kept
fresh; load; hook
PS1="(venv) $PS1"
hook
check "later prompt change is kept" "$(shown)" "bar (venv) > "
hook
check "and still kept on the next prompt" "$(shown)" "baz (venv) > "

# --- a tool that saves the prompt and puts it back later (virtualenv
# activate, then deactivate) does not leave an old word behind
fresh; load; hook
saved="$PS1"
PS1="(venv) $PS1"
hook; hook
PS1="$saved"
hook
check "restored old prompt shows one word" "$(shown)" "1❤ > "

# --- sourcing the script again does not stack segments
fresh; load; hook
load; hook
check "sourcing twice shows one word" "$(shown)" "bar > "
if [[ -z "$ZSH_VERSION" ]]; then
    check "bash hook installed once" "${PROMPT_COMMAND[*]}" "_mantra_prompt"
fi

# --- mantra text is shown as written, never expanded or executed
check_special() {
    fresh
    special_word='Hi! a $(touch '"$STATE_DIR"'/pwned) `echo X` 50% b\n $HOME'
    MANTRA=("$special_word")
    load; hook
    check "special characters shown literally$1" "$(shown)" "$special_word > "
    check "special characters counted in width$1" "$(counted)" "$special_word > "
    if [[ -e "$STATE_DIR/pwned" ]]; then
        echo "  FAIL: mantra text was executed$1"; FAILED=1
    else
        echo "  ok: mantra text is not executed$1"
    fi
}
check_special ""
if [[ -n "$ZSH_VERSION" ]]; then
    setopt promptbang
    check_special " (PROMPT_BANG)"
    unsetopt promptbang
fi

# --- unusable state files: one warning, then it keeps working in memory
fresh
MANTRA_IDX="$STATE_DIR/missing-dir/idx"
MANTRA_CYC="$STATE_DIR/missing-dir/cyc"
load 2> "$STATE_DIR/err"
got=""
for i in 1 2 3 4; do
    hook 2>> "$STATE_DIR/err"
    got="${got}[$(shown)]"
done
check "works without state files" "$got" "[foo > ][bar > ][baz > ][1❤ > ]"
check "warns exactly once" "$(grep -c . "$STATE_DIR/err")" "1"
hook 2>> "$STATE_DIR/err"
load 2>> "$STATE_DIR/err"
hook 2>> "$STATE_DIR/err"
check "sourcing again keeps in-memory progress" "$(shown)" "bar > "
check "and does not warn again" "$(grep -c . "$STATE_DIR/err")" "1"

# --- a state path that is a directory is treated the same way
fresh
mkdir "$STATE_DIR/a-dir"
MANTRA_CYC="$STATE_DIR/a-dir"
load 2> "$STATE_DIR/err"
got=""
for i in 1 2 3 4 5; do
    hook 2>> "$STATE_DIR/err"
    got="${got}[$(shown)]"
done
check "works when a state path is a directory" "$got" \
    "[foo > ][bar > ][baz > ][1❤ > ][foo > ]"
check "warns exactly once for a directory" "$(grep -c . "$STATE_DIR/err")" "1"

# --- a state path that is a FIFO is not opened (that would block the shell)
fresh
if mkfifo "$STATE_DIR/a-fifo" 2>/dev/null; then
    MANTRA_IDX="$STATE_DIR/a-fifo"
    load 2> "$STATE_DIR/err"
    hook 2>> "$STATE_DIR/err"
    check "works when a state path is a FIFO" "$(shown)" "foo > "
    check "warns exactly once for a FIFO" "$(grep -c . "$STATE_DIR/err")" "1"
fi

# --- sourcing with unusable state files does not end a shell that uses set -e
fresh
got="$(MANTRA_IDX="$STATE_DIR/missing-dir/idx" "$SHELL_NAME" -ec \
    'source "$1/mantra.sh"; echo survived' _ "$ROOT" 2>/dev/null)"
check "survives set -e with unusable state files" "$got" "survived"

# --- works in a shell that treats unset variables as errors (set -u)
fresh
got="$(MANTRA_IDX="$MANTRA_IDX" MANTRA_CYC="$MANTRA_CYC" MANTRA_MODE=rhythmic \
    "$SHELL_NAME" -uc 'unset PS1 PROMPT_COMMAND; source "$1/mantra.sh"
        for i in 1 2 3 4 5 6 7 8 9 10 11 12 13; do _mantra_render; done
        echo "finished"' _ "$ROOT" 2>&1)"
check "works with set -u" "$got" "finished"
# 13 prompts of the default 5-word mantra: two full rounds and one pause.
check "state advanced with set -u" "$(cat "$MANTRA_IDX") $(cat "$MANTRA_CYC")" "0 2"

# --- state is saved when the noclobber option is on
fresh; load
set -C
hook 2> /dev/null; hook 2> /dev/null
set +C
check "saves with noclobber" "$(cat "$MANTRA_IDX")" "2"
check "still saving after noclobber" "$_MANTRA_PERSIST" "1"

# --- an empty state file (another terminal is mid-write) does not reset
fresh; load; hook; hook
: > "$MANTRA_IDX"
hook
check "empty state file keeps position" "$(shown)" "baz > "

# --- deleting the state files in an open shell resets the mantra
fresh; load; hook; hook
mv "$MANTRA_IDX" "$STATE_DIR/old-idx"
mv "$MANTRA_CYC" "$STATE_DIR/old-cyc"
hook 2> "$STATE_DIR/err"
check "deleted state files restart at first word" "$(shown)" "foo > "
check "state file is recreated" "$(cat "$MANTRA_IDX" 2>/dev/null)" "1"
check "no warning when state files are deleted" "$(grep -c . "$STATE_DIR/err")" "0"

# --- the shared cycle count is only written when a cycle completes
fresh; load; hook
echo 5 > "$MANTRA_CYC"
hook
check "cycle count from another terminal is kept" "$(cat "$MANTRA_CYC")" "5"

# --- bash: an existing PROMPT_COMMAND ending in a comment or & still works
if [[ -z "$ZSH_VERSION" ]]; then
    for existing in ': # a comment' ': &'; do
        fresh
        PROMPT_COMMAND="$existing"
        load
        eval "$PROMPT_COMMAND" 2> "$STATE_DIR/err"
        wait
        check "hook runs after '$existing'" "$(shown)" "foo > "
        check "no error after '$existing'" "$(grep -c . "$STATE_DIR/err")" "0"
    done
    PROMPT_COMMAND="_mantra_prompt"
fi

# --- bash: another command whose name merely contains the hook's name does
# not count as the hook being installed
if [[ -z "$ZSH_VERSION" ]]; then
    fresh
    my_mantra_prompt_setup() { :; }
    PROMPT_COMMAND="my_mantra_prompt_setup"
    load; load
    eval "$PROMPT_COMMAND"
    check "hook added next to a similar name" "$(shown)" "foo > "
    check "and added only once" "$PROMPT_COMMAND" \
        "my_mantra_prompt_setup
_mantra_prompt"
    fresh
    PROMPT_COMMAND=": other; _mantra_prompt"
    load
    check "hook after a semicolon is recognized" "$PROMPT_COMMAND" \
        ": other; _mantra_prompt"
    PROMPT_COMMAND="_mantra_prompt"
fi

# --- zsh with PROMPT_PERCENT off: plain word, no markers shown as text
if [[ -n "$ZSH_VERSION" ]]; then
    fresh
    MANTRA=("50% sure" "second")
    unsetopt promptpercent
    load; hook
    check "plain word without PROMPT_PERCENT" "$(shown)" "50% sure > "
    hook
    check "one word at a time without PROMPT_PERCENT" "$(shown)" "second > "
    setopt promptpercent
    hook
    check "back to normal with PROMPT_PERCENT" "$(shown)" "1❤ > "

    # a prompt rebuilt by a theme that happens to contain the last word
    fresh
    MANTRA=("work" "rest")
    unsetopt promptpercent
    load; hook
    PS1="work dir > "
    hook
    check "rebuilt prompt keeps its own text" "$(shown)" "rest work dir > "
    PS1="(venv) $PS1"
    hook
    check "prefix added by another tool is kept" "$(shown)" "1❤ (venv) work dir > "
    setopt promptpercent
fi

# --- COLORS and MANTRA_ITALIC set before sourcing are respected
fresh
COLORS=("34")
MANTRA_ITALIC=0
load; hook
check "custom color and no italic" "$_MANTRA_STYLE" "34"
fresh; load; hook
check "default color with italic" "$_MANTRA_STYLE" "3;35"

# --- the hook itself succeeds after a failed command, so it does not set
# off ERR traps (the shell restores the command's own status afterwards)
fresh; load
(exit 3); hook
check "hook returns success after a failed command" "$?" "0"

# --- sourcing again during a pause keeps the remaining silent prompts
fresh
MANTRA_PAUSE=2
load
for i in 1 2 3 4 5 6 7 8 9; do hook; done
check "first silent prompt" "$(shown)" "> "
load; hook
check "sourcing again keeps the pause" "$(shown)" "> "
hook
check "word returns after the pause" "$(shown)" "foo > "

# --- an empty mantra adds nothing (bash treats an empty array as not set
# and uses the default mantra, so this only applies to zsh)
if [[ -n "$ZSH_VERSION" ]]; then
    fresh
    MANTRA=()
    load; hook
    check "empty mantra leaves prompt alone" "$(shown)" "> "
fi

if [[ "$FAILED" == "0" ]]; then
    echo "  all passed"
fi
exit "$FAILED"
