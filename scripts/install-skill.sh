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
skill_files=(SKILL.md agents/openai.yaml)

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
    for file in "${skill_files[@]}"; do
        if [[ -L $1/$file || ! -f $1/$file || ! -s $1/$file ]]; then
            refuse "Expected $1/$file to be a nonempty regular file."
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

# Match .git entries of any type without following symbolic links.
check_for_checkouts() {
    local directory=$1 git_entry
    if ! git_entry=$(find -P "$directory" -iname .git -print -quit); then
        printf 'Could not inspect %s for Git checkouts.\n' "$directory" >&2
        return 1
    fi
    if [[ -n $git_entry ]]; then
        printf 'Found Git metadata at %s inside the installation.\n' "${git_entry#"$directory"/}" >&2
        return 1
    fi
}

check_destination() {
    if [[ -L $destination ]]; then
        refuse 'The destination is a symbolic link.'
    fi
    if [[ ! -e $destination ]]; then
        return
    fi
    check_directories "$destination"
    check_ancestors "$source_dir" "$destination"
    check_for_checkouts "$destination" ||
        refuse 'Make sure the destination contains no Git checkouts.'
}
check_destination

# Prepare a complete copy on the same filesystem as the destination.
work=$(mktemp -d "$PWD/.no-staging.XXXXXXXX")
prepared=$work/no-staging
previous=$work/previous/no-staging
lock=$PWD/.no-staging.lock
locked=0

# Keep the prepared directory as the working directory so we can verify its
# identity after the rename. A skipped mv can still return success.
publish() (
    local parent=$PWD
    cd -P -- "$prepared" || return 1
    mv -n -- "$prepared" "$parent/" &&
        [[ ! -e $prepared && ! -L $prepared && ! -L $destination && . -ef $destination ]]
)

restore_previous() {
    [[ ! -e $destination && ! -L $destination ]] &&
        mv -n -- "$previous" "$PWD/" &&
        [[ ! -e $previous && ! -L $previous ]]
}

remove_previous() (
    local entry parent name
    # Record children before parents. A writer with an open directory can
    # still add names after the last check, so never remove a tree recursively.
    find -P "$previous" -depth -print0 > "$work/entries" || return 1
    check_for_checkouts "$previous" || return 1
    while IFS= read -r -d '' entry; do
        parent=${entry%/*}
        name=./${entry##*/}
        # Work relative to the physical parent, not through a substituted link.
        cd -P -- "$parent" && [[ $PWD == "$parent" ]] || return 1
        if [[ ! -L $name && -d $name ]]; then
            rmdir -- "$name" || return 1
        else
            rm -f -- "$name" || return 1
        fi
    done < "$work/entries"
    [[ ! -e $previous && ! -L $previous ]]
)

remove_work() {
    # Only a failed, unpublished transfer may need recursive removal.
    if (( $1 != 0 )) && [[ -d $prepared ]]; then
        rm -rf -- "$prepared" || return 1
    fi
    if [[ -d $work/previous ]]; then
        rmdir -- "$work/previous" || return 1
    fi
    if [[ -f $work/entries ]]; then
        rm -f -- "$work/entries" || return 1
    fi
    rmdir -- "$work"
}

cleanup() {
    local status=$?
    trap '' HUP INT TERM
    if (( status != 0 )) && [[ -e $previous || -L $previous ]] && ! restore_previous; then
        printf 'Could not restore the previous installation. It remains at %s.\n' "$previous" >&2
    elif (( status == 0 )) && [[ -d $previous ]] && ! remove_previous; then
        printf 'Installed %s successfully.\n' "$destination" >&2
        printf 'Warning: Kept the backup at %s for inspection.\n' "$previous" >&2
    elif ! remove_work "$status"; then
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

printf '%s\n' "${skill_files[@]}" | rsync -a --files-from=- -- "$source_dir/" "$prepared/"
check_skill "$prepared"
for file in "${skill_files[@]}"; do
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
    # A writer outside the lock may have changed the tree just before mv.
    # Refuse before publishing so the EXIT trap can restore the moved tree.
    check_directories "$previous"
    check_for_checkouts "$previous" ||
        refuse 'Cannot safely replace the previous installation.'
fi
publish || refuse 'Could not move the prepared skill into place.'
