# mantra-cli

A mantra in your shell prompt, one word or phrase at a time.

Every time you press `Enter`, the next word or phrase of your mantra appears
in front of your prompt. When the mantra is complete you get a small heart
with the number of rounds you have done, then a few quiet prompts, and it
starts again.

```
breathe in ~/project $ git status
breathe out ~/project $ make test
let go ~/project $ git commit -m "fix"
1❤ ~/project $ git push
breathe in ~/project $
```

It is a single shell script for **bash** and **zsh**. It has no dependencies
and starts no extra processes, so your prompt stays as fast as it was.

## Why

Many of us spend the day typing commands, whatever else is going on in the
world or in our heads. This puts a few words you chose yourself in the one
place you are certain to look, again and again.

Two things keep it from turning into wallpaper:

- **Repetition.** One word or phrase per prompt, in order, so the mantra is said
  slowly over the course of your work instead of flashing by all at once.
- **Pauses.** After a round the prompt stays plain for a random number of
  commands. The words go away and come back, so you notice them again.

## Install

```bash
git clone https://github.com/universalquijote/mantra-cli.git
```

Then add one line to the end of your `~/.bashrc` or `~/.zshrc`:

```bash
source /path/to/mantra-cli/mantra.sh
```

Open a new terminal and press `Enter` a few times.

Put the line **after** anything that sets up your prompt (a theme, oh-my-zsh,
starship and so on). The script only adds its own text in front of the prompt
you already have and leaves the rest alone, so things like a Python virtualenv
prefix keep working. Sourcing it more than once is harmless.

Tested with bash 5.1 and zsh 5.8 on Linux.

## Make it your own

All settings are plain shell variables. Set them **before** the `source` line.

### Your mantra

Out of the box the script shows a placeholder, one word per prompt:
`I` · `make` · `my` · `own` · `mantra`. It is there to be replaced.

Use any words or phrases you like, in any language. Each entry in the list
is shown on its own prompt. The example at the top of this page is:

```bash
MANTRA=("breathe in" "breathe out" "let go")
source /path/to/mantra-cli/mantra.sh
```

The words do not have to be a mantra in the strict sense. A line of a poem, a
reminder to yourself or a short prayer works just as well. For instance, the
four phrases widely used today in Ho'oponopono, a Hawaiian practice of
reconciliation and forgiveness, are not a mantra, but they fit the same slow
repetition:

```bash
MANTRA=(
    "I am sorry"
    "please forgive me"
    "thank you"
    "I love you"
)
```

A few more ideas:

```bash
# A traditional mantra
MANTRA=("om" "mani" "padme" "hum")    # Tibetan Buddhist
MANTRA=("so" "ham")                   # Sanskrit, said with the breath: "I am that"

# Loving-kindness phrases
MANTRA=("may I be happy" "may I be well" "may I be at peace")

# A reminder to yourself
MANTRA=("one thing" "at a time")
MANTRA=("festina" "lente")            # Latin: "make haste slowly"

# For programmers (attributed to Kent Beck)
MANTRA=("make it work" "make it right" "make it fast")

# A poem, one line per prompt (Basho)
MANTRA=("old pond" "a frog jumps in" "the sound of water")
```

Set only one `MANTRA`; if you set several, the last one before the `source`
line is used.

Words are shown exactly as written. Characters such as `$`, `` ` ``, `\`, `%`
and `!` are safe to use and are never run as shell code.

### Pauses

```bash
MANTRA_MODE=random    # a random number of quiet prompts, 0 to MANTRA_PAUSE_MAX
MANTRA_PAUSE_MAX=7

MANTRA_MODE=rhythmic  # always exactly MANTRA_PAUSE quiet prompts
MANTRA_PAUSE=1
```

`random` is the default. Pauses begin after the second round; the first round
runs straight into the second.

### Colors

Each round uses the next color in the list. The default is a set of magenta
and pink shades. Give your own list as ANSI color codes:

```bash
COLORS=("34" "1;34" "38;5;111")
```

The words are shown in *italic*. To turn that off:

```bash
MANTRA_ITALIC=0
```

## Where the count is kept

Two small files in your home directory:

```
~/.mantra_idx     # which entry comes next
~/.mantra_cycles  # how many rounds are complete
```

- **Reset:** delete the two files. This also works while a shell is open.
- **Move them:** set `MANTRA_IDX` and `MANTRA_CYC` to other paths.
- **Several terminals:** the files are shared, so the mantra continues from
  one terminal to the next. Pauses are counted separately in each terminal.
  If two terminals draw a prompt at the very same moment, they may show the
  same entry.
- **If the files cannot be used:** the script says so once and keeps counting
  in memory for that shell.

If you change `MANTRA` and want to start at its first entry, reset as above.

## Uninstall

Remove the `source` line from your startup file and open a new terminal.
Delete `~/.mantra_idx` and `~/.mantra_cycles` if you no longer want them.

## Tests

```bash
tests/run.sh
```

Runs the test suite under bash and, if it is installed, zsh. The tests keep
their state in a temporary directory, remove it when they finish, and do not
touch your own `~/.mantra_idx` and `~/.mantra_cycles`. The bash tests need
bash 4.4 or newer and are skipped on older versions.

## License

MIT. See [LICENSE](LICENSE).
