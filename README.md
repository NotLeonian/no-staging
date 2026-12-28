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

Clone the repository outside `~/.agents/skills/`. If you run Codex on Windows,
install the [plugin](#plugin) using PowerShell. On macOS and Linux, use Bash
or Zsh to install either the plugin or the standalone skill.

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

Use these commands only in a POSIX environment where your shell and Codex
share the same home directory. If you use WSL, run both in the same WSL
distribution.

Check that `HOME` contains the absolute path to your home directory.
If `HOME` is unset, empty, or relative, the commands report an error and
stop before creating any directories or links.

If you run Codex on Windows or cannot create symbolic links, use the
[plugin](#plugin). By default,
[Git Bash copies the directory](https://gitforwindows.org/symbolic-links.html#creating-symbolic-links)
when you run `ln -s`, so updates to the checkout would not reach Codex.

Link the skill directory so Codex reads `SKILL.md` and the explicit
invocation policy in `agents/openai.yaml` directly from the checkout.

If you previously copied the skill or cloned the repository into
`~/.agents/skills/no-staging/`, move that directory to an
unused location outside `~/.agents/skills/` first. Keep the entire
directory, including local edits and any `.git/` directory. If you moved
a checkout, update it to the latest version before creating the link.

Run these commands once from the repository root. If either `SKILL.md`
or `agents/openai.yaml` is missing, the commands stop before creating the
link. If an entry with the same name already exists, `ln` leaves it
untouched. Skip this step if the link already points to the intended
skill directory.

```console
case "$(uname -s)" in
  MINGW*|MSYS*|CYGWIN*|*_NT-*)
    echo "Use the Codex plugin on Windows." >&2
    false
    ;;
  *) true ;;
esac &&
case "${HOME-}" in
  /*)
    skill="$PWD/plugin/skills/no-staging"
    test -f "$skill/SKILL.md" &&
      test -f "$skill/agents/openai.yaml" &&
      mkdir -p "$HOME/.agents/skills" &&
      ln -s "$skill" "$HOME/.agents/skills/"
    ;;
  *)
    echo "HOME must be an absolute path." >&2
    false
    ;;
esac
```

To update the skill, update the checkout in place and start a new Codex
thread. The link also exposes uncommitted edits. Moving or deleting the
checkout breaks the link.

## Usage

After installation, start a new Codex thread, type `$`, and select the skill.

Codex shows the plugin name as a prefix for plugin installations. It can
also show this prefix when the link points into the plugin directory.
If you see the prefix, include it in the prompt.

```text
$no-staging:no-staging

Fix the broken links in README.md and leave the changes unstaged.
```

If Codex shows the short name, use it as follows.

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
