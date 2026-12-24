#!/usr/bin/env bash
# mantra.sh - show one word or phrase of a mantra in front of every shell prompt.
# Source this file from ~/.bashrc or ~/.zshrc (after your theme or prompt setup).

# The mantra: a list of words or phrases, one shown per prompt.
# Override by defining MANTRA before sourcing this script.
# The default is only a placeholder: the point is to choose your own words.
if [[ -z ${MANTRA+x} ]]; then
    MANTRA=(
        "I"
        "make"
        "my"
        "own"
        "mantra"
    )
fi

# Files to store current index and cycle count.
MANTRA_IDX="${MANTRA_IDX:-$HOME/.mantra_idx}"
MANTRA_CYC="${MANTRA_CYC:-$HOME/.mantra_cycles}"

# ANSI color codes to rotate through after each cycle.
# Override by defining COLORS before sourcing this script.
# Cycle through shades of magenta (rosa/lila) only. Avoid green, red and yellow.
# Use both basic ANSI colors and a few 256-color codes for variety.
if [[ -z ${COLORS+x} ]]; then
    COLORS=(
        "35"        # magenta
        "95"        # bright magenta
        "1;35"      # bold magenta
        "38;5;129"  # dark pink
        "38;5;135"  # medium pink
        "38;5;165"  # magenta
        "38;5;171"  # light magenta
        "38;5;198"  # hot pink
        "38;5;199"  # fuchsia
        "38;5;200"  # magenta
        "38;5;201"  # light fuchsia
        "38;5;206"  # bright pink
    )
fi

# Option to disable italic formatting. Set MANTRA_ITALIC=0 to turn it off.
MANTRA_ITALIC="${MANTRA_ITALIC:-1}"

# Every segment this script adds to the prompt starts and ends with the same
# markers, whatever word it shows. That lets the script find and remove its
# own segments later, including old copies that another tool saved and put
# back (a virtualenv does this on deactivate). The start marker is two empty
# zero-width groups: it prints nothing and is unlikely to appear elsewhere.
if [[ -n "${ZSH_VERSION:-}" ]]; then
    _MANTRA_SEG_START='%{%}%{%}'
    _MANTRA_SEG_END="%{"$'\e'"[0m%} "
else
    _MANTRA_SEG_START='\[\]\[\]'
    _MANTRA_SEG_END='\[\e[0m\] '
fi

# Text and color of the current segment. The prompt refers to these by name
# where the shell allows it, so the mantra text is never run as shell code.
_MANTRA_TEXT=""
_MANTRA_STYLE=""

# In-memory copy of the state. Used on its own when the files are unusable.
# Sourcing the script again with the same state paths keeps all of this, so
# progress is not lost and the warning is not repeated.
if [[ "${_MANTRA_STATE_PATHS:-}" != "$MANTRA_IDX:$MANTRA_CYC" ]]; then
    _MANTRA_STATE_PATHS="$MANTRA_IDX:$MANTRA_CYC"
    _MANTRA_IDX_VAL=0
    _MANTRA_CYC_VAL=0
    _MANTRA_PERSIST=1
    # Pending number of pauses before printing the next word.
    # Each pause results in a prompt with no mantra output.
    MANTRA_PAUSE_PENDING=0
fi

# Stop saving state to disk and say so once.
_mantra_disable_persist() {
    [[ "$_MANTRA_PERSIST" == "1" ]] || return 0
    _MANTRA_PERSIST=0
    echo "mantra: cannot use state files $MANTRA_IDX and $MANTRA_CYC;" \
         "progress will not be saved" >&2
}

# Create the state files if they do not exist, also when they are deleted
# while the shell is open (that is how the counter is reset).
# Start with index 0 so the first word is shown immediately.
_mantra_init_state() {
    [[ "$_MANTRA_PERSIST" == "1" ]] || return 0
    local f
    for f in "$MANTRA_IDX" "$MANTRA_CYC"; do
        # Only create what does not exist: writing to something else that is
        # already there (a FIFO, say) could block the shell.
        if [[ ! -e "$f" ]]; then
            # "|| true": a failure is handled just below, also under set -e.
            { echo 0 >| "$f"; } 2>/dev/null || true
        fi
        if [[ ! -f "$f" || ! -r "$f" || ! -w "$f" ]]; then
            _mantra_disable_persist
            return 0
        fi
    done
}

# Set _MANTRA_NUM to $1 as a plain non-negative integer, or 0 if it is not one.
# State files are never evaluated as arithmetic expressions.
_mantra_num() {
    local v="${1//[[:space:]]/}"
    case "$v" in
        ''|*[!0-9]*) v=0 ;;
    esac
    if (( ${#v} > 15 )); then
        v=0
    fi
    _MANTRA_NUM=$((10#$v))
}

# Load index and cycle count into _MANTRA_IDX_VAL and _MANTRA_CYC_VAL.
_mantra_load_state() {
    _mantra_init_state
    [[ "$_MANTRA_PERSIST" == "1" ]] || return 0
    # If a read fails, keep the values already in memory rather than
    # treating the failure as 0 and overwriting saved progress.
    local idx_text cyc_text
    if ! { idx_text="$(<"$MANTRA_IDX")" && cyc_text="$(<"$MANTRA_CYC")"; } 2>/dev/null; then
        _mantra_disable_persist
        return 0
    fi
    # An empty file usually means another terminal is in the middle of
    # writing it. Keep the value in memory then, instead of going back to 0.
    if [[ -n "${idx_text//[[:space:]]/}" ]]; then
        _mantra_num "$idx_text"
        _MANTRA_IDX_VAL=$_MANTRA_NUM
    fi
    if [[ -n "${cyc_text//[[:space:]]/}" ]]; then
        _mantra_num "$cyc_text"
        _MANTRA_CYC_VAL=$_MANTRA_NUM
    fi
}

# Write the in-memory state back to the files. The cycle file is shared with
# other terminals, so it is only written when a cycle completes ($1 == 1).
# ">|" writes even when the noclobber option is set.
_mantra_save_state() {
    [[ "$_MANTRA_PERSIST" == "1" ]] || return 0
    if ! { echo "$_MANTRA_IDX_VAL" >| "$MANTRA_IDX"; } 2>/dev/null; then
        _mantra_disable_persist
        return 0
    fi
    if [[ "$1" == "1" ]]; then
        if ! { echo "$_MANTRA_CYC_VAL" >| "$MANTRA_CYC"; } 2>/dev/null; then
            _mantra_disable_persist
        fi
    fi
}

# Compute how many pause lines to print at the end of a cycle.
_mantra_set_pause() {
    local mode="${MANTRA_MODE:-random}"
    local max_pause rhythm_pause
    _mantra_num "${MANTRA_PAUSE_MAX:-7}"
    max_pause=$_MANTRA_NUM
    _mantra_num "${MANTRA_PAUSE:-1}"
    rhythm_pause=$_MANTRA_NUM

    if [[ "$mode" == "rhythmic" ]]; then
        MANTRA_PAUSE_PENDING=$rhythm_pause
    else
        MANTRA_PAUSE_PENDING=$(( RANDOM % (max_pause + 1) ))
    fi
}

# Pick the next word (or the cycle counter) and its color, then advance the
# state. Results go to _MANTRA_TEXT and _MANTRA_STYLE.
_mantra_next() {
    _mantra_load_state
    local idx=$_MANTRA_IDX_VAL
    local cyc=$_MANTRA_CYC_VAL

    # ${array[@]:offset:1} counts from 0 in both bash and zsh.
    local color="35"
    if (( ${#COLORS[@]} > 0 )); then
        # shellcheck disable=SC2124
        color="${COLORS[@]:$((cyc % ${#COLORS[@]})):1}"
    fi
    if [[ "$MANTRA_ITALIC" != "0" ]]; then
        _MANTRA_STYLE="3;${color}"
    else
        _MANTRA_STYLE="${color}"
    fi

    local cycle_done=0
    if (( idx >= ${#MANTRA[@]} )); then
        # Show the number of cycles completed, this one included.
        _MANTRA_TEXT="$((cyc + 1))❤"
        if (( cyc > 0 )); then
            _mantra_set_pause
        fi
        cyc=$((cyc + 1))
        idx=0
        cycle_done=1
    else
        # shellcheck disable=SC2124
        _MANTRA_TEXT="${MANTRA[@]:$idx:1}"
        idx=$((idx + 1))
    fi

    _MANTRA_IDX_VAL=$idx
    _MANTRA_CYC_VAL=$cyc
    _mantra_save_state "$cycle_done"
}

# Remove every mantra segment from the prompt: each stretch from a start
# marker to the nearest end marker after it.
_mantra_strip() {
    # Plain segment used when zsh has PROMPT_PERCENT off (see _mantra_render).
    # It has no markers, so it is only removed where the prompt still holds
    # the exact text this script produced last time. A prompt rebuilt by a
    # theme since then no longer contains the word and is left alone.
    if [[ -n "${_MANTRA_PLAIN_SEG:-}" ]]; then
        local plain_base="${_MANTRA_PLAIN_PS1#"$_MANTRA_PLAIN_SEG"}"
        PS1="${PS1/"$_MANTRA_PLAIN_PS1"/$plain_base}"
        _MANTRA_PLAIN_SEG=""
        _MANTRA_PLAIN_PS1=""
    fi

    local before after
    while [[ "${PS1:-}" == *"$_MANTRA_SEG_START"* ]]; do
        before="${PS1%%"$_MANTRA_SEG_START"*}"
        after="${PS1#*"$_MANTRA_SEG_START"}"
        [[ "$after" == *"$_MANTRA_SEG_END"* ]] || break
        PS1="${before}${after#*"$_MANTRA_SEG_END"}"
    done
}

# Runs before each prompt: take out the previous segment and add the next one.
# The rest of the prompt is left as it is, so changes made by other tools
# (virtualenv, themes) are kept.
# Always returns 0: the shell restores the status of the last command itself
# after the prompt hooks, and a failing hook would set off ERR traps.
_mantra_render() {
    _mantra_strip

    if (( MANTRA_PAUSE_PENDING > 0 )); then
        MANTRA_PAUSE_PENDING=$((MANTRA_PAUSE_PENDING - 1))
        return 0
    fi
    if (( ${#MANTRA[@]} == 0 )); then
        return 0
    fi

    _mantra_next

    # Only the color codes are marked as zero-width (\[ \] in bash, %{ %} in
    # zsh). The text itself must be counted, or line editing breaks.
    local esc=$'\e'
    local body
    if [[ -n "${ZSH_VERSION:-}" ]]; then
        # With PROMPT_BANG a literal ! must be doubled.
        if [[ -o promptbang ]]; then
            _MANTRA_TEXT="${_MANTRA_TEXT//\!/!!}"
        fi
        if [[ ! -o promptpercent ]]; then
            # zsh is not interpreting % sequences, so there is no way to mark
            # color codes as zero-width. Show the plain word without color.
            if [[ -o promptsubst ]]; then
                _MANTRA_PLAIN_SEG="\${_MANTRA_TEXT} "
            else
                _MANTRA_PLAIN_SEG="${_MANTRA_TEXT} "
            fi
            PS1="${_MANTRA_PLAIN_SEG}${PS1:-}"
            _MANTRA_PLAIN_PS1="$PS1"
            return 0
        fi
        # A literal % must be doubled in a zsh prompt.
        _MANTRA_TEXT="${_MANTRA_TEXT//\%/%%}"
        if [[ -o promptsubst ]]; then
            body="%{${esc}[\${_MANTRA_STYLE}m%}\${_MANTRA_TEXT}"
        else
            body="%{${esc}[${_MANTRA_STYLE}m%}${_MANTRA_TEXT}"
        fi
    else
        # In POSIX mode bash expands variables in the prompt even when
        # promptvars is off.
        if shopt -q promptvars || shopt -qo posix; then
            # shellcheck disable=SC2016
            body='\[\e[${_MANTRA_STYLE}m\]${_MANTRA_TEXT}'
        else
            # No variable expansion in the prompt: put the text in directly,
            # with backslashes doubled so bash shows them as they are.
            body="\\[\\e[${_MANTRA_STYLE}m\\]${_MANTRA_TEXT//\\/\\\\}"
        fi
    fi

    PS1="${_MANTRA_SEG_START}${body}${_MANTRA_SEG_END}${PS1:-}"
    return 0
}

# Bash integration using PROMPT_COMMAND.
_mantra_prompt() {
    _mantra_render
}

# Zsh integration using precmd hook.
_mantra_precmd() {
    _mantra_render
}

_mantra_init_state

# Shell specific hooks. The hook is added last so that it runs after tools
# that rebuild the prompt on every command. In bash it goes on a line of its
# own, so an existing PROMPT_COMMAND ending in "&" or a comment keeps working.
if [[ -n "${ZSH_VERSION:-}" ]]; then
    autoload -Uz add-zsh-hook
    add-zsh-hook precmd _mantra_precmd
else
    # Look for the hook as a whole word in any element, so that a longer
    # name such as my_mantra_prompt_setup does not count as the hook.
    _mantra_nl=$'\n'
    _mantra_re='(^|[^A-Za-z0-9_])_mantra_prompt($|[^A-Za-z0-9_])'
    _mantra_installed=0
    for _mantra_pc in ${PROMPT_COMMAND[@]+"${PROMPT_COMMAND[@]}"}; do
        if [[ "$_mantra_pc" =~ $_mantra_re ]]; then
            _mantra_installed=1
        fi
    done
    if [[ "$_mantra_installed" == "0" ]]; then
        # Bash 5.1 and later run every element of an array PROMPT_COMMAND.
        # Older versions only run the first one, so there the hook is
        # added to that element, which is what the plain assignment does.
        if [[ "$(declare -p PROMPT_COMMAND 2>/dev/null)" == "declare -a"* ]] &&
           (( BASH_VERSINFO[0] > 5 ||
              (BASH_VERSINFO[0] == 5 && BASH_VERSINFO[1] >= 1) )); then
            PROMPT_COMMAND+=(_mantra_prompt)
        else
            # shellcheck disable=SC2128,SC2178
            PROMPT_COMMAND="${PROMPT_COMMAND:+${PROMPT_COMMAND:-}${_mantra_nl}}_mantra_prompt"
        fi
    fi
    unset _mantra_nl _mantra_re _mantra_installed _mantra_pc
fi
