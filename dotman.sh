#!/bin/bash

####
# Script for managing dotfiles.
# Manages all dotfiles indide separate didectory which mirrors layout of users HOME
# It can:
# copy files from HOME directory to the $HOME/dotfiles
# and automatically create symlincs on their places
# Restore those symlinks back to files
# Place symlinks of the files to their corecponding locations
# Safely remove only its own links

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

# Move files or folders to dotfiles directory
# automatially place symlink on their places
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

        # Validate arg. Skip all unaceptable files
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

        ### Verbose valdation of the file
        # echo "Source path: $full_path"
        # echo "Destination path: $dest_path"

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
    echo "Files can't be adopted: $error"

    if [[ "$error" -gt 0 ]] ; then
        return 1
    fi
}


# Restore symlinks created with "adopt" pointing to the dotfiles directory
# Work only on such symlinks
# should be used on symlink, not the file in dotfiles directory
restore(){
    local arg
    local full_path
    local relative_path
    local link_path
    local expected_target
    local error
    local success_counter

        # Check if argument spesified
    if [[ $# -lt 1 ]] ; then
        echo "Error: No files spesified"
        return 1
    fi

    error=0
    success_counter=0

    for arg in "$@"; do

        # Skip unaccptable input files
        # Check if file is valid
        if ! full_path=$(realpath -s "$arg"); then
            echo "Error: Can not resolve path: $arg"
            (( error += 1 ))
            continue
        # check if file exist, dangling symlinks are accptable
        elif [[ ! -e "$full_path" && ! -L "$full_path" ]] ; then
            echo "Error: $arg Does not exist"
            (( error += 1 ))
            continue
        # reject files outside users HOME directory
        elif [[ "$full_path" != "$HOME"/* ]] ; then
            echo "Error: $arg path is outside HOME"
            (( error += 1 ))
            continue
        fi

        relative_path=${full_path#"$HOME/"}
        expected_target="$dots_dir"/"$relative_path"

        # Link validation
        # check if its a symlink and create variable link_path
        if ! link_path=$(readlink "$full_path"); then
            echo "Error: $arg is not a symlink"
            (( error += 1 ))
            continue
        # check if link leads to its dotfiles object
        elif [[ "$link_path" != "$expected_target" ]]; then
            echo "Error: $arg not leads to its expected object inside dotfiles"
            (( error += 1 ))
            continue
        elif [[ ! -e "$link_path" && ! -L "$link_path" ]]; then
            echo "Error: Sorce file for $arg does not exist"
            (( error += 1 ))
            continue
        fi

        ### verbose validation of the files
        # echo "Link: $arg"
        # echo "Link target: $link_path"
        # echo "Expected target: $expected_target"
        # echo "Destination: $full_path"

        # replace symlink with actual file
        # delete symlink
        if rm -- "$full_path"; then
            # move ofriginal file on place of the symlink
            if mv -- "$link_path" "$full_path"; then
                echo "Success, $arg was restored"
                (( success_counter += 1 ))
            else
                echo "Error: Could not restore: $arg"
                # Attempt to restore link
                if ! ln -s -- "$link_path" "$full_path"; then
                    echo "Critical error: couldn't restore symlink for $arg"
                    echo "Current file location: $link_path"
                    echo "Link location: $full_path"
                    (( error += 1 ))
                    continue
                fi
                (( error += 1 ))
                continue
            fi
        else
            echo "Error: Unable to remove symlink: $arg"
            (( error += 1 ))
            continue
        fi

    done

    echo "Files restored: $success_counter"
    echo "Files can't be restored: $error"

    if [[ "$error" -gt 0 ]] ; then
        return 1
    fi
}

### TODO: apply function
# Deloy symlinks of the files to their coresponding locations
# Linking workflow will look like:
# Link single file: dotman apply .config/kitty/kitty.conf
# Link folder: dotman apply .config/nvim
# Link allfiles inside folder will follow general shell regular expression rule,
# just like with "adopt": dotman apply .config/sway/*
#
# If file already exist, must be way to safely handle this
# notify and skip or parameter (like '-f | --force') ro automatically create backup of the original
# and place symlink on its place
apply(){
    local arg
    local error
    local success_counter
    local dots_path
    local in_home

    error=0
    success_counter=0

    # Check if argument spesified
    if [[ $# -lt 1 ]] ; then
        echo "Error: No files spesified"
        return 1
    fi

    for arg in "$@"; do
        dots_path="$dots_dir/$arg"
        in_home="$HOME/$arg"

        ### Verbose file validation
        echo "Dotfiles location: $dots_path"
        echo "In HOME location: $in_home"

        # Skip unacceptable input files
        # check if file exist, dangling symlinks are acceptable
        if [[ ! -e "$dots_path" && ! -L "$dots_path" ]]; then
            echo "Error: $arg dotfile not exist"
            (( error += 1 ))
            continue
        # check if it exists at coresponding location in HOME
        elif [[ -e "$in_home" || -L "$in_home" ]]; then
            echo "Error: $arg already exists at destination location"
            echo "To resolve it, remove or rename it"
            (( error += 1 ))
            continue
        fi


        if mkdir -p -- "$(dirname "$in_home")"; then
            if ln -s -- "$dots_path" "$in_home"; then
                (( success_counter += 1 ))
            else
                echo "Error: Can't apply $arg"
                (( error += 1 ))
                continue
            fi
        else
            echo "Error: Can't create directory for $arg"
            (( error += 1 ))
            continue
        fi


    done

    echo "Files applied: $success_counter"
    echo "Files can't be applied: $error"

    if [[ "$error" -gt 0 ]] ; then
        return 1
    fi
}

### TODO: rm fumction
# Safe way to auromatically cemove symlinks pointing to dotfiles directory
# sould be able to remove symlink only if its pointing to the dotfiles target
# no matter if it danggling even
# If provided directory, will find there symlinks for dotfiles and remove only them
# So, like 'restore' functio, but without restoring and checking if target exist

case "$1" in
    adopt)
        shift
        adopt "$@" || exit $?
        ;;
    apply)
        shift
        apply "$@" || exit $?
        ;;
    restore)
        shift
        restore "$@" || exit $?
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
