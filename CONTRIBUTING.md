# Contributing

Contributions to `no-staging` are welcome.

## Scope

Keep changes focused on the plugin's purpose: directing an agent to leave Git
working-tree changes unstaged.

Do not describe the skill as a Git hook, sandbox, access-control mechanism, or
guaranteed enforcement boundary.

For substantial behavioral changes, open an issue before preparing a pull
request.

## Documentation and Language

The [skill definition](plugin/skills/no-staging/SKILL.md) is authoritative.

When changing its behavior:

- update `README.md` and `README.ja.md` where necessary;
- preserve the same technical meaning in both READMEs;
- write all files except `README.ja.md` in English; and
- keep the documented limitations accurate.

Do not claim that the skill can control users, IDEs, other processes, other
agents, or Git itself.

The plugin manifest and the skill metadata have separate version scopes. Bump
the plugin version for packaging changes and the skill metadata version for
changes to its instruction contract. A change may require one or both.

## Packaging

Register the repository root as the marketplace. Keep the plugin manifest
and the complete skill directory under `plugin/`. Codex copies everything
in that directory, including Git-ignored files, into its local cache. Keep
test fixtures, environment files, and development tools outside it. Update
the expected file set in [the tests](tests/test_repository.py) when adding
files to the distribution.

## Testing Changes

Create a Python 3.13 virtual environment at `.venv` in the root of the Git
working tree. Activate it with `source .venv/bin/activate` in Bash or Zsh,
or `.venv\Scripts\Activate.ps1` in PowerShell on Windows. Install the pinned
packages and run the tests.

```console
python -m pip install --disable-pip-version-check -r tests/requirements.txt
python -B -m unittest discover -s tests -p 'test_*.py' -v
```

GitHub Actions runs automatically for pull requests and pushes to `main`.
Pushes to non-`main` pull request branches therefore produce only the
pull-request-triggered run. The workflow can also be dispatched manually. Each
run installs the pinned packages and runs the same suite on Windows, macOS, and
Ubuntu with Python 3.13. The suite validates the manifests, their cross-file
metadata, skill discovery, the core instruction contract, the Python check
configuration, and local documentation links.

The checker reads `.md` and `.markdown` files, matching extensions without
regard to case. Documents and local targets must belong to the same Git
inventory. It includes tracked and non-ignored untracked files present in
the working tree and their parent directories. Every symlink, intermediate
directory, and final destination must belong to the inventory, even before
`..`. A trailing slash requires a directory. The checker uses the filesystem
encoding for Git filenames and percent-encoded local paths. It skips Git
entries the host cannot decode and reports undecodable local links.
Paths beginning with `/` start at the repository root. Use an absolute web
URL for a route relative to a website's root.

For Markdown hyperlink targets, nonempty fragments must match a generated
heading anchor or an explicit `<a name>` custom anchor. The local heading-anchor
generator implements GitHub's documented rules, but it is not a live comparison
with GitHub rendering. Markdown source-line links such as `?plain=1#L10` are
checked against the target file's line range instead. The checker ignores
fragments for other file formats. For Markdown links it checks the part before
the first literal `:~:` and ignores the browser directive that follows.
An encoded `%3A~%3A` remains part of the anchor.

The CommonMark parser also handles tables and footnotes. The
checker inspects links and images in footnote text and raw HTML. It checks
each local image in an `img` or `source` element's `srcset` as well as the
`img` element's `src`. For duplicate HTML attributes, only the first value
counts. The checker skips remote URLs and links generated for footnote
markers. The suite does not replace the behavioral checks below.

The requirements file also pins Ruff, mypy, and Pyright. Run the Python checks
from the repository root after installing it:

```console
ruff format --check --config tests/pyproject.toml tests/test_repository.py
ruff check --config tests/pyproject.toml tests/test_repository.py
mypy --config-file tests/pyproject.toml tests/test_repository.py
pyright --project tests/pyproject.toml tests/test_repository.py
```

These commands use the Python 3.13 settings in `tests/pyproject.toml`. To apply
formatting, omit `--check` from the first command. The Pyright configuration
resolves installed packages from `.venv` at the repository root; install the
test packages in that environment or override the virtual-environment settings
locally when using a different environment.

Test behavioral changes in a disposable Git repository. Confirm that:

- the agent can create, edit, move, and delete working-tree files;
- the agent does not stage changes, even temporarily;
- staged changes that existed before the test remain unchanged;
- the agent avoids commands that intentionally modify the index;
- the agent asks for explicit permission when staging is required while the
  skill is active;
- a later user instruction involving staging takes precedence when the user
  does not explicitly invoke the skill in that turn, without a separate
  permission request solely because of the earlier invocation; and
- the final report distinguishes the agent's actions from pre-existing or
  external staged changes.

Check the JSON files and the working tree before submitting a change.

```console
python3 -m json.tool plugin/.codex-plugin/plugin.json
python3 -m json.tool .agents/plugins/marketplace.json
git diff --check
```

For a local Codex test, run these commands from the repository root.

```console
codex plugin marketplace add "$PWD"
codex plugin add no-staging@no-staging
```

Start a new Codex thread and invoke `$no-staging:no-staging` for the plugin.
Follow the [standalone instructions](README.md#standalone-skill) in a
separate environment. Select the linked skill by the name shown in Codex,
which may also include the plugin prefix.

## Pull Requests

A pull request should:

- explain the problem and the proposed behavior;
- identify changed limitations or compatibility assumptions;
- include documentation updates when behavior changes;
- avoid unrelated formatting or prose changes; and
- contain no generated or environment-specific files.

The skill governs an agent only while it is active. It does not prohibit human
contributors from using their normal Git workflow. If you test while the skill
is active, obtain the required permission before staging or committing. If a
later turn instructs the agent to stage or commit without explicitly invoking
the skill again, that instruction takes precedence. The earlier invocation
alone does not require separate permission.

## License

By submitting a contribution, you agree that it may be distributed under the
[Apache License 2.0](LICENSE).
