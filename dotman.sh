#!/bin/bash

####
# Script for managing dotfiles
# It copy files from HOME directory to the $HOME/dotfiles

set -e

# Check if at least one argument exist
if [[ $# -lt 1 ]] ; then
    echo "$0 [parameter] [filename]"
    exit 1
fi

dots_dir="$HOME"/dotfiles

inspect(){
    # Check if argument spesified
    if [[ $# -lt 1 ]] ; then
        echo "Error: no files spesified"
        return 1
    fi

    local error=0

    # Check whether path is symlink, file, dir or not exist
    for inspect_path in "$@" ; do
        if [[ -L "$inspect_path" ]]; then
            if ! [[ -e "$inspect_path" ]]; then
                echo "$inspect_path: It is a dangling symbolic link"
            else
                echo "$inspect_path: it is a symbolic link"
            fi
        elif [[ -f "$inspect_path" ]]; then
            echo "$inspect_path: It is a file"
        elif [[ -d "$inspect_path" ]]; then
            echo "$inspect_path: It is a directory"
        else
            echo "$inspect_path: Path do not exist"
            (( error += 1 ))
            continue
        fi

        echo "Original: $inspect_path"
        echo "Absolute: $(realpath "$inspect_path")"
    done

    return "$error"
}

# get relative path of the provided file
relative_path(){
    local object
    local full_path
    local in_home
    local error

    # Check if argument spesified
    if [[ $# -lt 1 ]] ; then
        echo "Error: no files spesified"
        return 1
    fi

    error=0
    for object in "$@" ; do
        if ! full_path=$(realpath "$object"); then
            echo "Error: cannot resolve path: $object"
            (( error += 1 ))
            continue
        elif ! [[ -e "$full_path" ]] ; then
            echo "Error: $object does not exist"
            (( error += 1 ))
            continue
        elif [[ "$full_path" == "$HOME" ]] ; then
            echo "."
        elif [[ "$full_path" == "$HOME"/* ]] ; then
            in_home=${full_path#"$HOME/"}
            echo "$in_home"
        elif [[ "$full_path" != "$HOME"/* ]] ; then
            echo "Error: $object path is outside HOME"
            (( error += 1 ))
            continue
        fi

    done

    if [[ error -gt 0 ]] ; then
        return 1
    fi
}

adopt(){
    local arg
    local full_path
    local relative_path
    local error
    local dest_path
    local success_counter

    # Check if argument spesified
    if [[ $# -lt 1 ]] ; then
        echo "Error: no files spesified"
        return 1
    fi

    error=0
    success_counter=0

    # Print remaining arguments
    for arg in "$@" ; do

        # Validate arg. Skip all unseptable files
        # check if file is exist without folowing symlinks (dangling symlincs are accepted)
        if ! full_path=$(realpath -s "$arg"); then
            echo "Error: Can not resolve path: $arg"
            (( error += 1 ))
            continue
        # check if file exist, dangling symlinks are accptable
        elif [[ ! -e "$full_path" && ! -L "$full_path" ]] ; then
            echo "Error: $arg Does not exist"
            (( error += 1 ))
            continue
        # detect if its a users HOME directory
        elif [[ "$full_path" == "$HOME" ]] ; then
            echo "Error: Can not adopt HOME direcroty"
            (( error += 1 ))
            continue
        # reject files outside users HOME directory
        elif [[ "$full_path" != "$HOME"/* ]] ; then
            echo "Error: $arg path is outside HOME"
            (( error += 1 ))
            continue
        # reject dotfiles directory and it contains
        elif [[ "$full_path" == "$dots_dir" || "$full_path" == "$dots_dir"/* ]] ; then
            echo "Error: Can not adopt dotfiles directory"
            (( error += 1 ))
            continue
        fi

        # detect symlink
        if [[ -L "$full_path" ]] ; then
            echo "Warn: $arg is a symlink"
        fi

        # variables for relative and destination paths of the file
        relative_path=${full_path#"$HOME/"}
        dest_path="$dots_dir/$relative_path"

        # Check if file already exist in dotfies directory
        if [[ -e "$dest_path" || -L "$dest_path" ]] ; then
            echo "Error: $dest_path already exist"
            (( error += 1 ))
            continue
        fi
        (( success_counter += 1 ))

        echo "Source path: $full_path"
        echo "Destination path: $dest_path"

        # Create destination directory
        if mkdir -p "$(dirname "$dest_path")" ; then
            if mv -- "$full_path" "$dest_path" ; then
                if ln -s -- "$dest_path" "$full_path" ; then
                    echo "Success, $arg adopted"
                else
                    echo "Error: Can't create symlink"
                    if ! mv -- "$dest_path" "$full_path" ; then
                        echo "Critical error: couldn't restore $arg"
                        echo "Orifinal location: $full_path"
                        echo "Curent location: $dest_path"
                    fi
                    (( error +=1 ))
                    continue
                fi
            else
                echo "Error: Can't move $arg to dotfiles directory"
                (( error += 1 ))
                continue
            fi
        else
            echo "Error: can\`t create destination directory for $arg"
            (( error += 1 ))
            continue
        fi


    done

    echo "Files adopted: $success_counter"
    echo "Files cant be adopted: $error"

    if [[ "$error" -gt 0 ]] ; then
        return 1
    fi
}

case "$1" in
    adopt)
        shift
        adopt "$@" || exit $?
        ;;
    restore)
        echo "Error: Unsupported command"
        exit 1
        ;;
    inspect)
        shift
        inspect "$@" || exit $?
        ;;
    relative_path)
        shift
        relative_path "$@" || exit $?
        ;;
    *)
        echo "Error: Not supported parameter"
        exit 1
esac
