#!/usr/bin/env bash
set -eu
unset CDPATH

refuse() {
    printf 'Refusing to install into %s: %s\n' "$destination" "$1" >&2
    exit 1
}

destination="${HOME:?}/.agents/skills/no-staging"
if [[ $destination != /* ]]; then
    refuse 'HOME must be an absolute path.'
elif [[ $destination == */../* && ! -d $HOME ]]; then
    refuse 'HOME contains an unresolved parent directory. Use an existing home directory.'
fi

cd -P -- "$(dirname -- "$0")/.."
source_dir=$PWD/plugin/skills/no-staging
# rsync -a copies links as links. Check each parent before inspecting its children.
check_directories() {
    local dir
    for dir in "$@"; do
        if [[ -L $dir || ! -d $dir ]]; then
            refuse "The directory $dir is missing or is a symbolic link."
        fi
    done
}

check_skill() {
    local file
    check_directories "$1" "$1/agents"
    for file in "$1/SKILL.md" "$1/agents/openai.yaml"; do
        if [[ -L $file || ! -f $file || ! -s $file ]]; then
            refuse "Expected $file to be a nonempty regular file."
        fi
    done
}

check_directories plugin plugin/skills
check_skill "$source_dir"

# Compare directory identities so aliases and differences in case cannot hide overlap.
check_ancestors() {
    local directory=$1
    while [[ -n $directory ]]; do
        if [[ $directory -ef $2 ]]; then
            refuse 'The source and destination overlap. Use a separate checkout.'
        fi
        directory=${directory%/*}
    done
}

# Check the nearest existing parent before creating anything inside the source.
existing=${destination%/*}
while [[ -n $existing && ! -e $existing ]]; do
    existing=${existing%/*}
done
cd -P -- "${existing:-/}"
check_ancestors "$PWD" "$source_dir"

# Resolve the actual install parent before inspecting or replacing its contents.
mkdir -p -- "${destination%/*}"
cd -P -- "${destination%/*}"
destination=$PWD/no-staging

# Never replace a nested checkout. Do not follow destination links.
check_destination() {
    local git_entry
    if [[ -L $destination ]]; then
        refuse 'The destination is a symbolic link.'
    fi
    if [[ ! -e $destination ]]; then
        return
    fi
    check_directories "$destination"
    check_ancestors "$source_dir" "$destination"
    git_entry=$(find -P "$destination" -iname .git -print -quit) ||
        refuse 'Could not inspect the entire destination for Git checkouts.'
    if [[ -n $git_entry ]]; then
        refuse "Move the Git checkout containing $git_entry to a separate location first."
    fi
}
check_destination

# Prepare a complete copy on the same filesystem as the destination.
work=$(mktemp -d "$PWD/.no-staging.XXXXXXXX")
prepared=$work/no-staging
previous=$work/previous/no-staging
lock=$PWD/.no-staging.lock
locked=0

restore_previous() {
    [[ ! -e $destination && ! -L $destination ]] && mv -- "$previous" "$PWD/"
}

cleanup() {
    local status=$?
    trap '' HUP INT TERM
    if (( status != 0 )) && [[ -d $previous ]] && ! restore_previous; then
        printf 'Could not restore the previous installation. It remains at %s.\n' "$previous" >&2
    elif ! rm -rf -- "$work"; then
        if (( status == 0 )); then
            printf 'Installed %s successfully.\n' "$destination" >&2
        fi
        printf 'Warning: Could not remove all temporary files. Inspect %s.\n' "$work" >&2
    fi
    if (( locked )) && ! rmdir -- "$lock"; then
        printf 'Warning: Could not remove the installation lock at %s.\n' "$lock" >&2
    fi
    exit "$status"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

rsync -a -- "$source_dir/" "$prepared/"
check_skill "$prepared"
for file in SKILL.md agents/openai.yaml; do
    cmp -s "$source_dir/$file" "$prepared/$file" ||
        refuse "Could not verify the copy of $file."
done

# Atomic mkdir serializes the final check, replacement and any rollback.
mkdir -- "$lock" || refuse "Could not acquire the installation lock at $lock."
locked=1
check_destination
if [[ -d $destination ]]; then
    mkdir -- "$work/previous"
    mv -- "$destination" "$work/previous/"
fi
# Pass the parent to mv so it never appends a name inside an existing skill.
mv -- "$prepared" "$PWD/"
