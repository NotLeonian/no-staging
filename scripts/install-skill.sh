#!/usr/bin/env bash
set -euo pipefail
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
check_ancestors "$PWD" "$source_dir/agents"

# Resolve the actual install parent before inspecting or replacing its contents.
mkdir -p -- "${destination%/*}"
cd -P -- "${destination%/*}"
destination=$PWD/no-staging

# Probe the stat on PATH. Both formats report the link itself without -L.
identity() {
    local id
    id=$(stat "$stat_format" '%d:%i' -- "$1") || return 1
    [[ $id =~ ^-?[0-9]+:[0-9]+$ ]] || return 1
    printf '%s\n' "$id"
}

stat_format=-c
if ! parent_id=$(identity . 2>/dev/null); then
    stat_format=-f
    parent_id=$(identity .) || refuse 'Cannot read device and inode numbers with stat.'
fi
source_id=$(identity "$source_dir")
source_agents_id=$(identity "$source_dir/agents")

# Read regular files through stdin so the digest is independent of the name.
# Never open a symlink target, FIFO or device to compute a fingerprint.
fingerprint() {
    local digest
    if [[ -L $1 || ! -f $1 ]]; then
        printf '%s\n' '-'
        return 0
    fi
    if command -v sha256sum >/dev/null; then
        digest=$(sha256sum < "$1") || return 1
    else
        digest=$(shasum -a 256 < "$1") || return 1
    fi
    digest=${digest%%[[:space:]]*}
    [[ $digest =~ ^[[:xdigit:]]{64}$ ]] || return 1
    printf '%s\n' "$digest"
}

# Linux bind mounts can share a device number. Compare kernel mount IDs
# instead of interpreting version-dependent mountpoint exit codes.
mount_id() {
    local id
    if [[ ! -r /proc/self/mountinfo ]] || ! id=$(findmnt -rn -o ID -T "$1") ||
        [[ ! $id =~ ^[0-9]+$ ]]; then
        printf 'Could not determine the mount ID of %s.\n' "$1" >&2
        return 1
    fi
    printf '%s\n' "$id"
}

check_mount() {
    local path=$1 id=$2 mount
    if [[ ${id%%:*} == "${parent_id%%:*}" ]]; then
        [[ $OSTYPE == linux* && ! -L $path ]] || return 0
        mount=$(mount_id "$path") || return 1
        [[ $mount == "$parent_mount" ]] && return 0
    fi
    printf 'Refusing to replace a mount point at %s.\n' "$path" >&2
    return 1
}

# Check each directory before listing its immediate children. Only the
# locked scan records entries for cleanup, in parent-before-child order.
inspect_tree() {
    local root=$1 mode=$2 i directory entry id relative digest count=0
    local -a directories=("$root") directory_ids=("$checked_id")
    for ((i=0; i<${#directories[@]}; i++)); do
        directory=${directories[i]}
        [[ ! -L $directory && -d $directory ]] || return 1
        [[ $(identity "$directory") == "${directory_ids[i]}" ]] || return 1
        check_mount "$directory" "${directory_ids[i]}" || return 1
        # The source itself may be a bind mount of an ordinary directory here.
        if [[ ${directory_ids[i]} == "$source_id" || ${directory_ids[i]} == "$source_agents_id" ]]; then
            printf 'The source and destination overlap at %s.\n' "$directory" >&2
            return 1
        fi
        # Use a stable, NUL-delimited order for comparing complete inventories.
        if ! find -P "$directory" -mindepth 1 -maxdepth 1 -print0 |
            LC_ALL=C sort -z > "$work/entries"; then
            printf 'Could not inspect %s.\n' "$directory" >&2
            return 1
        fi
        while IFS= read -r -d '' entry; do
            if [[ ${entry##*/} == .[Gg][Ii][Tt] ]]; then
                printf 'Found Git metadata at %s inside the installation.\n' "${entry#"$root"/}" >&2
                return 1
            fi
            id=$(identity "$entry") || return 1
            if [[ ! -L $entry && -d $entry ]]; then
                directories+=("$entry")
                directory_ids+=("$id")
            else
                check_mount "$entry" "$id" || return 1
            fi
            relative=${entry#"$root"/}
            if [[ $mode == record ]]; then
                if ! digest=$(fingerprint "$entry"); then
                    printf 'Could not calculate the checksum of %s.\n' "$entry" >&2
                    return 1
                fi
                paths+=("$relative")
                ids+=("$id")
                parents+=("${directory_ids[i]}")
                fingerprints+=("$digest")
            elif [[ $mode == verify ]]; then
                (( count < ${#paths[@]} )) || return 1
                [[ $relative == "${paths[count]}" && $id == "${ids[count]}" ]] || return 1
                ((count+=1))
            fi
        done < "$work/entries"
    done
    [[ $mode != verify || $count == "${#paths[@]}" ]]
}

check_destination() {
    checked_id=
    if [[ -L $destination ]]; then
        refuse 'The destination is a symbolic link.'
    fi
    if [[ ! -e $destination ]]; then
        return
    fi
    check_directories "$destination"
    check_ancestors "$source_dir" "$destination"
    if [[ $OSTYPE == linux* ]]; then
        parent_mount=$(mount_id .) || refuse 'Cannot identify the parent mount.'
    fi
    checked_id=$(identity "$destination") || refuse 'Cannot identify the destination.'
    inspect_tree "$destination" "$1" || refuse 'Cannot safely replace the destination.'
}

# Prepare a complete copy on the same filesystem as the destination.
work=$(mktemp -d "$PWD/.no-staging.XXXXXXXX")
prepared=$work/no-staging
previous=$work/previous/no-staging
lock=$PWD/.no-staging.lock
locked=0
paths=()
ids=()
parents=()
fingerprints=()

move_previous() (
    cd -P -- "$destination" || return 1
    [[ $(identity .) == "$checked_id" ]] &&
        mv -- "$destination" "$work/previous/" &&
        [[ ! -L $previous && . -ef $previous ]]
)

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

# A writer can replace the file between stat and mv. Check the actual file
# in a private directory before unlinking it, and put it back on failure.
remove_file() {
    local name=$1 expected=$2 digest=$3 moved=$work/removing/${1##*/}
    mv -n -- "$name" "$work/removing/" || return 1
    if [[ $(identity "$moved") == "$expected" && $(fingerprint "$moved") == "$digest" ]] &&
        rm -f -- "$moved"; then
        return 0
    fi
    if ! mv -n -- "$moved" ./ || [[ -e $moved || -L $moved ]]; then
        printf 'Could not restore %s. Inspect %s.\n' "$name" "$work/removing" >&2
    fi
    return 1
}

remove_previous() (
    local i entry parent name
    [[ $(identity "$previous") == "$checked_id" ]] || return 1
    inspect_tree "$previous" verify || return 1
    # Check all contents before deleting anything. A writer can edit an open
    # file without changing its device or inode, even after the rename.
    for ((i=0; i<${#paths[@]}; i++)); do
        entry=$previous/${paths[i]}
        [[ $(identity "$entry") == "${ids[i]}" ]] || return 1
        [[ $(fingerprint "$entry") == "${fingerprints[i]}" ]] || return 1
    done
    mkdir -- "$work/removing" || return 1
    # Remove children before their parents.
    for ((i=${#paths[@]}-1; i>=0; i--)); do
        entry=$previous/${paths[i]}
        parent=${entry%/*}
        name=./${entry##*/}
        # Pin the parent before checking the entry. Never delete through a
        # replacement directory, even when its physical pathname is identical.
        cd -P -- "$parent" && [[ $PWD == "$parent" ]] || return 1
        [[ $(identity .) == "${parents[i]}" ]] || return 1
        check_mount . "${parents[i]}" || return 1
        [[ $(identity "$name") == "${ids[i]}" ]] || return 1
        if [[ ! -L $name && -d $name ]]; then
            rmdir -- "$name" || return 1
        else
            remove_file "$name" "${ids[i]}" "${fingerprints[i]}" || return 1
        fi
    done
    rmdir -- "$work/removing" || return 1
    [[ $(identity "$previous") == "$checked_id" ]] && rmdir -- "$previous"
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

check_destination check
printf '%s\n' "${skill_files[@]}" | rsync -a --files-from=- -- "$source_dir/" "$prepared/"
check_skill "$prepared"
for file in "${skill_files[@]}"; do
    cmp -s "$source_dir/$file" "$prepared/$file" ||
        refuse "Could not verify the copy of $file."
done

# Atomic mkdir serializes the final check, replacement and any rollback.
mkdir -- "$lock" || refuse "Could not acquire the installation lock at $lock."
locked=1
check_destination record
if [[ -n $checked_id ]]; then
    mkdir -- "$work/previous"
    move_previous || refuse 'The checked destination could not be moved aside safely.'
    # A writer outside the lock may have changed the tree just before mv.
    # Refuse before publishing so the EXIT trap can restore the moved tree.
    inspect_tree "$previous" check && [[ $(identity "$previous") == "$checked_id" ]] ||
        refuse 'Cannot safely replace the previous installation.'
fi
publish || refuse 'Could not move the prepared skill into place.'
