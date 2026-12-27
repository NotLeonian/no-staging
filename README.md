# no-staging

[Japanese](README.ja.md)

`no-staging` is a Codex plugin containing an explicitly invoked Agent Skill for
Git tasks whose changes must remain unstaged.

The [skill](plugin/skills/no-staging/SKILL.md) applies only when the user
explicitly invokes it. It directs the agent to edit the working tree normally
while avoiding commands that intentionally change the Git index or staging area.

## Behavior

The skill directs the agent to:

- leave added, modified, moved, and deleted files unstaged;
- avoid `git add`, `git stage`, `git commit`, `git mv`, `git rm`, and any
  other command that intentionally changes the index;
- preserve staged changes that existed before the task;
- use read-only Git inspection commands when needed;
- ask for explicit permission if completing the task requires staging; and
- report the changed files at the end and state that it did not stage them.

The restriction applies even to temporary staging.

## Installation

Clone the repository and choose either the plugin or the standalone skill.
The examples use Bash or Zsh.

```console
git clone https://github.com/NotLeonian/no-staging.git
cd no-staging
```

### Plugin

Register the repository root as a local marketplace and install the plugin.

```console
codex plugin marketplace add "$PWD"
codex plugin add no-staging@no-staging
```

Codex copies everything in `plugin/` into its cache, including files ignored
by Git. Keep local files such as `.env` and `.venv/` outside that directory.

If you installed version 0.1.0 from a working tree, its cache may contain a
copy of the entire checkout. After updating the checkout, remove the old
plugin and reinstall it from the registered marketplace.

```console
codex plugin remove no-staging@no-staging
codex plugin add no-staging@no-staging
```

### Standalone skill

Keep the checkout outside `~/.agents/skills/no-staging/`. If you cloned
the repository there, move the whole checkout, including `.git/`, to a
separate location before installing.

Run the [installer](scripts/install-skill.sh) from the repository root to
install or update the skill and its invocation policy in `agents/openai.yaml`.
Use an absolute path for `HOME`. If the path contains `..`, it must already
resolve to a directory.

Back up local edits first. A successful update replaces the entire installed
directory, including any files you added. The installer uses `rsync` to copy
only `SKILL.md` and `agents/openai.yaml` to a temporary directory and compares
both files with the originals. If copying or verification fails, the previous
installation stays in place.

Only one installer can replace the skill at a time. If another installer
holds the lock, wait for it to finish and retry. If an interrupted run
leaves `~/.agents/skills/.no-staging.lock` behind, confirm that no installer
is running before removing the empty lock directory with `rmdir`.

If the new skill is installed but cleanup fails, the installer exits
successfully (status `0`) and prints a warning with the location of the
remaining files. Inspect them before removing them.

The installer stops before copying if the source and destination overlap
or the destination is a symlink. It checks the destination and each
subdirectory for a mount point before listing its contents. It skips
symlink targets and stops if it finds a `.git` entry or a mount point,
or if it cannot complete the scan. Move nested checkouts outside the
destination and unmount any files or directories mounted there before retrying.

The installer accepts both GNU and BSD `stat` syntax. To check for overlap,
it compares each directory in the installation with the source skill
directory and its `agents/` subdirectory. This also catches a directory
bind-mounted at the source. On Linux, checking an existing installation
requires `findmnt` from util-linux and access to `/proc/self/mountinfo`.
The installer compares mount IDs to detect bind mounts even within the
same filesystem.

During an update, the installer records the device and inode numbers of
the old directory and its contents. It uses `sort -z` to order paths and
`sha256sum` or `shasum -a 256` to record a SHA-256 checksum for each regular
file. It moves the directory aside, verifies that it moved the directory
it inspected, and scans it again. If a check fails or the installer cannot
verify that the new skill is in place, it tries to restore the old directory
without overwriting a competing installation. If restoration fails, it
reports the backup location.

Before deleting anything from the backup, the installer compares the full
list of paths, device and inode numbers, and checksums with the original
records. If it detects a change, it keeps the entire backup. During cleanup
it rechecks each entry and its parent, verifies each regular file's checksum
again just before deletion, and removes directories only when empty.
If a check fails during cleanup, the installer stops and reports where
to find the remaining files.

The source files `SKILL.md` and `agents/openai.yaml` must be regular files.
Neither the files nor the directories on their paths starting at `plugin/`
may be symlinks.

```console
bash scripts/install-skill.sh
```

## Usage

Start a new Codex thread after installation. If you installed the plugin,
use the qualified name.

```text
$no-staging:no-staging

Fix the broken links in README.md and leave the changes unstaged.
```

If you installed the standalone skill, use the short name.

```text
$no-staging

Make the requested changes, but leave every change unstaged.
```

The skill is not selected automatically for ordinary Git tasks, requests to
leave changes unstaged, staging-related risks, or mentions of the skill.
A plain-language request alone does not invoke the skill, even if it names
the skill. Discussing, maintaining, installing, or configuring the skill does
not invoke it.

If the user requests an action involving staging in a later turn without
explicitly invoking the skill again, that instruction takes precedence over
the skill. The earlier invocation alone does not require separate permission.

## Limitations

`no-staging` is an instruction for an agent, not a Git enforcement mechanism.

- It is not a Git hook, sandbox, permission system, or operating-system access
  control.
- It applies only while the host has loaded the skill and the agent follows
  it.
- It cannot prevent a user, IDE, background process, another agent, or another
  session from changing the index.
- It does not remove or unstage changes that were already staged.
- It allows files in the working tree to be created, edited, moved, or
  deleted. It does not protect working-tree content or create backups.
- It does not apply to version-control systems other than Git, and it does not
  prohibit writes unrelated to staging.
- It is not a general Git safety policy. Operations unrelated to staging
  remain subject to the host's other instructions and safeguards.
- Third-party commands may have index-changing side effects that the skill
  cannot independently block.
- While the skill is active, a task that inherently requires staging cannot
  proceed until the user gives explicit permission. A later instruction
  involving staging takes precedence if the user does not explicitly invoke
  the skill again in that turn.

Git commands commonly treated as read-only can still invoke FSMonitor, filters,
external diff helpers, pagers, or other configured programs. They may also
refresh index metadata without staging file content. This skill protects the
intended staging state; it does not guarantee that `.git/index` remains
byte-for-byte unchanged or that inspection commands have no side effects.
Use separate technical controls, a trusted execution policy, or a companion
such as `codex-read-only-approver` when those guarantees matter.

A final statement that the agent did not stage files describes the agent's own
actions. It does not prove that the repository contains no staged changes from
another source.

## Verification

Inspect the staging state before and after the task:

```console
git status --short
git diff --cached --name-only
```

If the repository already had staged changes, compare the output before and
after rather than expecting the second command to be empty. These commands are
inspection examples, not enforcement.

## Repository Validation

Before publishing, check the JSON syntax and look for whitespace errors in
the working-tree diff.

```console
python3 -m json.tool plugin/.codex-plugin/plugin.json
python3 -m json.tool .agents/plugins/marketplace.json
git diff --check
```

## Testing

Create and activate a Python 3.13 virtual environment at `.venv` in the
root of the Git working tree, then run the following commands.

```console
python -m pip install --disable-pip-version-check -r tests/requirements.txt
python -B -m unittest discover -s tests -p 'test_*.py' -v
```

The tests check that `plugin/` contains only the manifest, skill definition,
and invocation policy. They validate the JSON files, cross-check the plugin
and marketplace metadata, verify skill discovery and the core `no-staging`
instructions, and verify the Python check configuration.

The link checker reads `.md` and `.markdown` files, regardless of case. It
includes tracked and non-ignored untracked files present in the working tree.
Local links must point to a tracked or non-ignored untracked file in the
working tree or a directory containing such a file. The same rule applies
to symlinks and every intermediate directory.
Paths beginning with `/` start at the repository root. Use an absolute web
URL for a route relative to a website's root.

For hyperlinks to Markdown documents, the tests also verify nonempty fragments
against generated heading anchors and explicit `<a name>` custom anchors.
Heading anchors are generated locally from GitHub's documented rules for case,
whitespace, punctuation, markup, and duplicate headings. This is not a live
comparison with GitHub rendering, so future GitHub changes and uncommon Unicode
edge cases may differ. GitHub Markdown source-line links such as
`?plain=1#L10` are checked against the target file's line range instead of its
heading anchors. The checker skips fragments for other file formats. In a
Markdown link such as `#setup:~:text=example` or `?plain=1#L10:~:text=example`,
it checks the anchor or line number before `:~:` and ignores the browser
directive that follows.

The checker uses the CommonMark preset in `markdown-it-py` with tables and
footnotes enabled. It also checks links and images in raw HTML, including
local images in `srcset`. The tests do not simulate an agent or prove that
an agent will follow the skill.

The GitHub Actions workflow runs automatically for pull requests and pushes to
`main`. Pushes to non-`main` pull request branches therefore produce only the
pull-request-triggered run. The workflow can also be dispatched manually. Each
run installs the pinned packages and runs the same test suite on Windows,
macOS, and Ubuntu with Python 3.13.

The contributor-facing Ruff, mypy, and Pyright commands are documented in
[CONTRIBUTING.md](CONTRIBUTING.md). The requirements file pins those tools as
well as the packages used to parse Markdown.

## Repository Layout

```text
no-staging/
├── .github/
│   └── workflows/
│       └── ci.yml
├── .agents/
│   └── plugins/
│       └── marketplace.json
├── plugin/
│   ├── .codex-plugin/
│   │   └── plugin.json
│   └── skills/
│       └── no-staging/
│           ├── agents/
│           │   └── openai.yaml
│           └── SKILL.md
├── scripts/
│   └── install-skill.sh
├── tests/
│   ├── pyproject.toml
│   ├── requirements.txt
│   └── test_repository.py
├── .editorconfig
├── .gitattributes
├── .gitignore
├── CONTRIBUTING.md
├── LICENSE
├── README.ja.md
├── README.md
└── SECURITY.md
```

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md).

## Security

See [SECURITY.md](SECURITY.md) for the security policy and reporting
instructions. Do not use this skill as a security boundary.

## License

Licensed under the [Apache License 2.0](LICENSE).
