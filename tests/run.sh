#!/usr/bin/env bash
# Run the test suite under bash and (if installed) zsh, with prompt variable
# expansion both on and off. State goes to a temporary directory, never $HOME.

cd "$(dirname "$0")/.." || exit 1
status=0

for mode in on off posix; do
    bash --norc --noprofile tests/test_mantra.sh "$mode" || status=1
done

if command -v zsh >/dev/null 2>&1; then
    for mode in on off; do
        zsh -f tests/test_mantra.sh "$mode" || status=1
    done
else
    echo "zsh not installed, skipping zsh tests"
fi

if [[ "$status" == "0" ]]; then
    echo "All tests passed"
else
    echo "Some tests FAILED" >&2
fi
exit "$status"
