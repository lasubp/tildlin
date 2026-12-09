#!/bin/bash

#####
# Simple script to install main ome inside users path directory
# Default is '$HOME/.local/bin' for symlink
# and for app itself - '$HOME/.local/share/'

orig="./tildlin.sh"
dest="$HOME/.local/bin"

## testing variants
# orig="./test1"
# dest="./dest_dir/test1"

if ! [[ -d "$(dirname "$dest")" ]]; then
    printf 'Error: Default instalation directory not exist.\n'
    printf 'Defaul destination: "%s"\n' "$(dirname "$dest")"
    printf 'You can palce it in whatewer directory inside your path, but then this script will not work.\n'
    printf 'Ditectories in PATH: "%s"\n' "$PATH"
    exit 1
fi

if [[ -e "$dest" ]]; then
    printf 'Allready installed.\n'
    #Compare if files are the same
    # Source: https://unix.stackexchange.com/a/397657
    if cmp -s "$orig" "$dest"; then
        printf 'Nothing to do.\n'
    else
        ## printf 'The file "%s" is different from "%s"\n' "$orig" "$dest"
        if cp "$orig" "$dest"; then
            printf 'Sucesfully updated.\n'
        else
            printf 'Error: Unable to install.\n'
            exit 1
        fi
    fi
else
    if cp "$orig" "$dest"; then
        printf 'Sucesfully installed.\n'
    else
        printf 'Error: Unable to install.\n'
        exit 1
    fi
fi