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
elif [[ -e $destination/.git || -L $destination/.git ]]; then
    refuse 'Move the Git checkout to a separate location first.'
fi

cd -P -- "$(dirname -- "$0")/../plugin/skills/no-staging"
source_dir=$PWD
if [[ ! -f SKILL.md || ! -f agents/openai.yaml ]]; then
    printf 'Incomplete skill in %s.\n' "$source_dir" >&2
    exit 1
fi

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

mkdir -p -- "${destination%/*}"
rsync -a --checksum --delete -- "$source_dir/" "$destination/"
