#!/bin/bash

### That script will move provided file by name or pattern to dotfiles directory
### and then automativally create sumlink back to original destination
### Link vill be created only for files that actually moved

set -e

DOTS="$HOME/dotfiles"
SOURCE_DIR="$1"
PATTERN="$2"
RELATIVE_DIR="${SOURCE_DIR#"$HOME"}"
DEST_DIR="$DOTS/$RELATIVE_DIR"

mkdir -p "$DEST_DIR"

shopt -s nullglob

array=( "$SOURCE_DIR"/$PATTERN )
if [[ "${#array[@]}" -gt 0 ]]; then
    for file in "${array[@]}"; do
        [[ -f "$file" ]] || continue

        filename=$(basename "$file")

        mv -- "$file" "$DEST_DIR/$filename"
        ln -s -- "$DEST_DIR/$filename" "$file"

        echo "Moved and linked:" "$file"
    done
else echo "No matches found"
fi
