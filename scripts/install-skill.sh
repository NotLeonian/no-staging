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
elif [[ -L $destination ]]; then
    refuse 'The destination is a symbolic link.'
fi

cd -P -- "$(dirname -- "$0")/.."
source_dir=$PWD/plugin/skills/no-staging
# rsync -a copies links as links. Check each parent before inspecting its children.
for dir in plugin plugin/skills "$source_dir" "$source_dir/agents"; do
    if [[ -L $dir || ! -d $dir ]]; then
        refuse "The source directory $dir is missing or is a symbolic link."
    fi
done
for file in "$source_dir/SKILL.md" "$source_dir/agents/openai.yaml"; do
    if [[ -L $file || ! -f $file ]]; then
        refuse "The source file $file must be a regular file."
    fi
done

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

check_ancestors "$source_dir" "$destination"
# Check the reverse direction before creating anything inside the source.
existing=$destination
while [[ -n $existing && ! -e $existing ]]; do
    existing=${existing%/*}
done
cd -P -- "${existing:-/}"
check_ancestors "$PWD" "$source_dir"

# Never let --delete remove a nested checkout. Do not follow destination links.
if [[ -d $destination ]]; then
    git_entry=$(find -P "$destination" -iname .git -print -quit) ||
        refuse 'Could not inspect the entire destination for Git checkouts.'
    if [[ -n $git_entry ]]; then
        refuse "Move the Git checkout containing $git_entry to a separate location first."
    fi
fi

mkdir -p -- "${destination%/*}"
rsync -a --checksum --delete -- "$source_dir/" "$destination/"
