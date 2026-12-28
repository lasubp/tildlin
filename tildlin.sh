#!/bin/bash

####
# Script for managing dotfiles.
# Manages all dotfiles inside separate directory which mirrors layout of users HOME
# It can:
# copy files from HOME directory to the $HOME/.local/share/tildlin/dotfiles
# and automatically create symlinks on their places
# Restore those symlinks back to files
# Place symlinks of the files to their corresponding locations
# Safely remove only its own links

set -e

readonly dots_dir="$HOME/.local/share/tildlin/dotfiles"
readonly dots_backup_dir="$HOME/.local/share/tildlin/dotfiles_backup"

#####
# Helper functions
##### =========================

# Pass errors to stderr, better way to show error messages
error() {
    echo "Error: $*" >&2
}

# check If its a git repo
is_git_repo(){
    local top
    top=$(git -C "$dots_dir" rev-parse --show-toplevel 2>/dev/null) || return 1
    [[ "$top" == "$(realpath "$dots_dir")" ]]
}

# Check if get URL is in git remote and name of that remote name
is_url_in_remote(){
    is_git_repo || return 1
    git -C "$dots_dir" remote -v | awk '{print $2}' | grep -qxF -- "$url"
}

# Expand directories for apply function
# takes directory and depth
# returns files inside taken directory on depth
expand_dir() {   # $1 = base directory in dots_dir, $2 = depth (0 = unlimited)
    local base=$1 d=$2
    if (( d == 0 )); then
        find "$base" -mindepth 1 -name .git -prune -o ! -type d -print0
    else
        # files and symlinks at any level up to d
        find "$base" -mindepth 1 -maxdepth "$d" -name .git -prune -o ! -type d -print0
        # directories exactly at level d are linked as a unit
        find "$base" -mindepth "$d" -maxdepth "$d" -name .git -prune -o -type d -print0
    fi
}

# dortm delete empty parent dir
rm_empty_parent(){
    local file
    local parent
    file="$1"
    parent="$(dirname "$file")"

    rmdir "$parent" 2>/dev/null || return 1

}

##### =========================
# End of helper functions
#####

# Move files or folders to dotfiles directory
# automatically place symlink on their places
adopt(){
    local arg
    local full_path
    local relative_path
    local error_counter
    local dest_path
    local success_counter

    # Check if argument specified
    if [[ $# -lt 1 ]] ; then
        error "No files specified"
        usage adopt >&2
        return 1
    fi

    error_counter=0
    success_counter=0

    # Print remaining arguments
    for arg in "$@" ; do

        # Validate arg. Skip all unacceptable files
        # check if file is exist without following symlinks (dangling symlinks are accepted)
        if ! full_path=$(realpath -s "$arg" 2>/dev/null); then
            error "Unable to resolve path: '$arg'"
            (( error_counter += 1 ))
            continue
        # check if file exist, dangling symlinks are acceptable
        elif [[ ! -e "$full_path" && ! -L "$full_path" ]] ; then
            error "'$arg' Does not exist"
            (( error_counter += 1 ))
            continue
        # detect if its a users HOME directory
        elif [[ "$full_path" == "$HOME" ]] ; then
            error "HOME directory is not acceptable"
            (( error_counter += 1 ))
            continue
        # reject files outside users HOME directory
        elif [[ "$full_path" != "$HOME"/* ]] ; then
            error "'$arg' path is outside HOME"
            (( error_counter += 1 ))
            continue
        # reject dotfiles directory and it contains
        elif [[ "$full_path" == "$dots_dir" || "$full_path" == "$dots_dir"/* ]] ; then
            error "'$dots_dir' directory is not acceptable"
            (( error_counter += 1 ))
            continue
        # reject parent directory of $dots_dir
        elif [[ "$dots_dir" == "$full_path"/* ]]; then
            error "Parent directory of '$dots_dir' not acceptable"
            (( error_counter += 1 ))
            continue
        fi

        # detect symlink
        if [[ -L "$full_path" ]] ; then
            echo "Warn: '$arg' is a symlink"
        fi

        # variables for relative and destination paths of the file
        relative_path=${full_path#"$HOME/"}
        dest_path="$dots_dir/$relative_path"

        # Check if file already exist in dotfiles directory
        if [[ -e "$dest_path" || -L "$dest_path" ]] ; then
            error "'$dest_path' already exist"
            (( error_counter += 1 ))
            continue
        fi

        ### Verbose validation of the file
        # echo "Source path: $full_path"
        # echo "Destination path: $dest_path"

        # Create destination directory
        if mkdir -p "$(dirname "$dest_path")" ; then
            if mv -- "$full_path" "$dest_path" ; then
                if ln -s -- "$dest_path" "$full_path" ; then
                    echo "Success, '$arg' adopted"
                    (( success_counter += 1 ))
                else
                    error "Unable to create symlink"
                    if ! mv -- "$dest_path" "$full_path" ; then
                        echo "Critical error: unable restore '$arg'"
                        echo "Original location: $full_path"
                        echo "Current location: $dest_path"
                    fi
                    (( error_counter +=1 ))
                    continue
                fi
            else
                error "Unable to move '$arg' to dotfiles directory"
                (( error_counter += 1 ))
                continue
            fi
        else
            error "Unable to create destination directory for '$arg'"
            (( error_counter += 1 ))
            continue
        fi


    done

    echo "Files adopted: $success_counter"
    echo "Files can't be adopted: $error_counter"

    if [[ "$error_counter" -gt 0 ]] ; then
        return 1
    else
        return 0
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
    local error_counter
    local success_counter
    local link

        # Check if argument specified
    if [[ $# -lt 1 ]] ; then
        error "No files specified"
        usage >&2
        return 1
    fi

    error_counter=0
    success_counter=0

    for arg in "$@"; do

        # Skip unaccountable input files
        # Check if file is valid
        if ! full_path=$(realpath -s "$arg" 2>/dev/null); then
            error "Unable to resolve path: $arg"
            (( error_counter += 1 ))
            continue
        # check if file exist, dangling symlinks are acceptable
        elif [[ ! -e "$full_path" && ! -L "$full_path" ]] ; then
            error "'$arg' does not exist"
            (( error_counter += 1 ))
            continue
        # reject files outside users HOME directory
        elif [[ "$full_path" != "$HOME"/* ]] ; then
            error "'$arg' path is outside HOME"
            (( error_counter += 1 ))
            continue
        fi

        relative_path=${full_path#"$HOME/"}
        expected_target="$dots_dir"/"$relative_path"

        # Link validation
        # check if its a symlink and create variable link_path
        if ! link_path=$(readlink "$full_path"); then
            error "'$arg' is not a symlink"
            (( error_counter += 1 ))
            continue
        # check if link leads to its dotfiles object
        elif [[ "$link_path" != "$expected_target" ]]; then
            error "'$arg' not leads to its expected object inside dotfiles"
            (( error_counter += 1 ))
            continue
        elif [[ ! -e "$link_path" && ! -L "$link_path" ]]; then
            error "Source file for '$arg' does not exist"
            (( error_counter += 1 ))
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
            # move original file on place of the symlink
            if mv -- "$link_path" "$full_path"; then
                echo "Success, '$arg' was restored"
                (( success_counter += 1 ))
            else
                error "Unable to restore '$arg'"
                # Attempt to restore link
                if ! ln -s -- "$link_path" "$full_path"; then
                    echo "Critical error: unable to restore symlink for '$arg'"
                    echo "Current file location: $link_path"
                    echo "Link location: $full_path"
                    (( error_counter += 1 ))
                    continue
                fi
                (( error_counter += 1 ))
                continue
            fi
        else
            error "Unable to remove symlink: $arg"
            (( error_counter += 1 ))
            continue
        fi

    done

    echo "Files restored: $success_counter"
    echo "Files can't be restored: $error_counter"

    if [[ "$error_counter" -gt 0 ]] ; then
        return 1
    else
        return 0
    fi
}

### 'apply' function
# Deploy symlinks of the files to their corresponding locations
# Linking workflow will look like:
# Link single file: tildlin apply .config/kitty/kitty.conf
# Link folder: tildlin apply .config/nvim
# Link allfiles inside folder will follow general shell regular expression rule,
# just like with "adopt": tildlin apply .config/sway/*
#
# If file already exist, must be way to safely handle this
# notify and skip or parameter (like '-f | --force') ro automatically create backup of the original
# and place symlink on its place
apply(){
    local arg
    local error_counter
    local success_counter
    local dots_path
    local in_home
    local opt
    local time_stamp
    local current_backup_dir
    local backup_count
    local oldest_backup
    local backup_limit
    local perform_backup
    local -a input_args
    local -a file_args
    local line
    local backed_up
    local recursive
    local depth
    local default_depth
    local file
    local is_empty

    error_counter=0
    success_counter=0
    time_stamp=$(date +%Y-%m-%d-%H%M%S)
    backup_limit=10
    perform_backup=false
    backed_up=false
    recursive=false
    default_depth=1

    # Check if argument specified
    if [[ $# -lt 1 ]] ; then
        error "No files specified"
        usage apply >&2
        return 1
    fi

    # Parse option for backup
    while (( $# > 0 )); do
        case "$1" in
            -b|--backup )
                perform_backup=true
                current_backup_dir="$dots_backup_dir"/"$time_stamp"

                # number of existing backups
                if mkdir -p -- "$dots_backup_dir"; then
                    backup_count=$(find "$dots_backup_dir" -mindepth 1 -maxdepth 1 -type d -name "????-??-??-??????" | wc -l)
                else
                    error "Unable to create directory for backups: $dots_backup_dir"
                    echo "Automatic backups are impossible"
                    perform_backup=false
                    (( error_counter += 1 ))
                fi
                ;;
            -r|--recursive)
                recursive=true
                ;;
            -d=*|--depth=*)
                depth=${1#*=}
                if ! [[ "$depth" =~ ^[0-9]+$ ]]; then
                    error "'$1': Only numeric values of depth are acceptable."
                    return 1
                fi
                recursive=true
                ;;
            -d|--depth)
                error "Unsupported option usage of '$1'"
                usahe apply >&2
                return 1
                ;;
            -*)
                error "Unsupported option '$1'"
                usage apply >&2
                return 1
                ;;
            * ) input_args+=("$1") ;;
        esac
        shift
    done

    # Check if argument specified
    if [[ "${#input_args[@]}" -eq 0 ]]; then
        error "No files specified"
        usage apply >&2
        return 1
    fi

    # recursion
    for arg in "${input_args[@]}"; do
        is_empty=true

        # Remove trailing slashing
        while [[ "$arg" == */ ]]; do
            arg=${arg%/}
        done
        arg=${arg#./}

        # $arg cleanup from $HOME in prompt and in relative location
        # remove $HOME from $arg
        if [[ "$arg" == "$HOME"/* ]]; then
            arg="${arg#"$HOME/"}"
        fi

        # reject ".", ".." and ""
        if [[ "$arg" == "." || "$arg" == ".." || "$arg" == "" || "$arg" == ../* || "$arg" == */../* || "$arg" == */.. ]]; then
            error "Unacceptable path: $arg"
            (( error_counter += 1 ))
            continue
        fi

        dots_path="$dots_dir/$arg"
        in_home="$HOME/$arg"

        # Skip unacceptable input files
        # check if file exist inside DOTFIES, dangling symlinks are acceptable
        if [[ ! -e "$dots_path" && ! -L "$dots_path" ]]; then
            error "'$arg' not managed by 'tildlin'"
            (( error_counter += 1 ))
            continue
        # check if there already link in HOME pointing to corresponding dotfiles location
        elif [[ -L "$in_home" && "$(readlink "$in_home")" == "$dots_path" ]]; then
            echo "'$arg' is already applied"
            continue
        # reject files inside already applied directory
        elif [[ -e "$in_home" && "$(realpath "$in_home")" == "$(realpath "$dots_path")" ]]; then
            error "'$arg' is inside applied directory"
            (( error_counter += 1 ))
            continue
        fi

        # get files inside directory if --recursive set
        if [[ "$recursive" == true && (-d "$dots_path" && ! -L "$dots_path") ]]; then
            while IFS= read -r -d '' file; do
                file_args+=("${file#"$dots_dir/"}")
                is_empty=false
            done < <(expand_dir "$dots_path" "${depth:-$default_depth}")
            if [[ "$is_empty" == true ]]; then
                error "Nothing to apply in: $arg"
                (( error_counter += 1 ))
                continue
            fi

        else
            file_args+=("$arg")
        fi
    done

    # main function loop
    for arg in "${file_args[@]}"; do

        backed_up=false
        dots_path="$dots_dir/$arg"
        in_home="$HOME/$arg"

        ### Verbose file validation
        # echo "arg: $arg"
        # echo "Dotfiles location: $dots_path"
        # echo "In HOME location: $in_home"

        # Skip unacceptable input files
        # check if file exist inside DOTFIES, dangling symlinks are acceptable
        if [[ ! -e "$dots_path" && ! -L "$dots_path" ]]; then
            error "'$arg' not managed by 'tildlin'"
            (( error_counter += 1 ))
            continue
        # check if there already link in HOME pointing to corresponding dotfiles location
        elif [[ -L "$in_home" && "$(readlink "$in_home")" == "$dots_path" ]]; then
            echo "'$arg' is already applied"
            continue
        # reject files inside already applied directory
        elif [[ -e "$in_home" && "$(realpath "$in_home")" == "$(realpath "$dots_path")" ]]; then
            error "'$arg' is inside applied directory"
            (( error_counter += 1 ))
            continue
        # check if it exists at corresponding location in HOME
        elif [[ -e "$in_home" || -L "$in_home" ]]; then

            # Perform backup if set
            if [[ "$perform_backup" == true ]]; then

                # Delete oldest backup dir if total count of backups is higher then $backup_limit
                while [[ "$backup_count" -ge "$backup_limit" ]]; do
                    # Get oldest
                    IFS= read -r -d $'\0' line < <(find "$dots_backup_dir" -mindepth 1 -maxdepth 1 -type d -name "????-??-??-??????" -printf '%T@ %p\0' 2>/dev/null | sort -z -n)
                    oldest_backup="${line#* }"
                    # prevent invalid deletion attempt
                    if [[ -z "$oldest_backup" ]]; then
                        error "Unable to identify oldest backup"
                        (( error_counter += 1 ))
                        continue 2
                    fi
                    # Deleting what get before
                    if ! rm -rf "$oldest_backup"; then
                        error "Unable to delete oldest backup: $oldest_backup"
                        echo "Backup count is higher than limit"
                        echo "Resolve this problem to create new backup"
                        (( error_counter += 1 ))
                        # applies to the parent loop, will not proceed with current working file
                        continue 2
                    else
                        echo "Deleted oldest backup which was over the limit: $oldest_backup"
                        ((backup_count--))
                    fi
                done

                # Create backup dir if not exist
                if ! [[ -d "$current_backup_dir" ]]; then
                    if mkdir -p "$current_backup_dir"; then
                        echo "Created backup directory: $current_backup_dir"
                    else
                        error "Unable to create directory for backups"
                        (( error_counter += 1 ))
                        continue
                    fi
                fi

                # Move file to backup location
                if [[ -e "$current_backup_dir" ]]; then
                    if mkdir -p "$(dirname "$current_backup_dir"/"$arg")"; then
                        if mv -- "$in_home" "$current_backup_dir"/"$arg"; then
                            echo "'$arg' backup created"
                            backed_up=true
                        else
                            error "Unable to perform backup for: $arg"
                            (( error_counter += 1 ))
                            continue
                        fi
                    else
                        error "Unable to create parent directory for: $arg"
                        (( error_counter += 1 ))
                        continue
                    fi
                fi

            # Default behavior if no option set, throw an error_counter
            else
                error "'$arg' already exists at destination location"
                (( error_counter += 1 ))
                continue
            fi
        fi

        # Create symlink for dotfile in users HOME
        if mkdir -p -- "$(dirname "$in_home")"; then
            if ln -s -- "$dots_path" "$in_home"; then
                (( success_counter += 1 ))
            else
                error "Unable to apply '$arg'"
                # If arg was backed up, attempt to restore
                if [[ "$backed_up" == true ]]; then
                    if ! mv -- "$current_backup_dir/$arg" "$in_home"; then
                        echo "Critical error: Unable to restore from backup: $arg"
                        echo "Current location: $current_backup_dir/$arg"
                        (( error_counter += 1 ))
                        continue
                    else
                        echo "Restored from backup '$arg'"
                        # Delete current backup directory if it empty
                        if [[ -z "$(find "$current_backup_dir" -mindepth 1 -maxdepth 1 -print -quit)" ]]; then
                            if rm -rf -- "$current_backup_dir"; then
                                echo "Current backup directory is empty, it will be deleted"
                            else
                                error "Current backup directory is empty, but unable to be deleted automatically: $current_backup_dir"
                                (( error_counter += 1 ))
                                continue
                            fi
                        fi
                    fi
                fi
                (( error_counter += 1 ))
                continue
            fi
        else
            error "Unable to create directory for '$arg'"
            (( error_counter += 1 ))
            continue
        fi


    done

    # Summary
    echo "Files applied: $success_counter"
    echo "Files can't be applied: $error_counter"

    if [[ "$error_counter" -gt 0 ]] ; then
        return 1
    else
        return 0
    fi
}

### rm function
# Safe way to automatically remove symlinks pointing to dotfiles directory
# should be able to remove symlink only if its pointing to the dotfiles target
# no matter if it dangling even
# If provided directory, will find there symlinks for dotfiles and remove only them
# So, like 'restore' function, but without restoring and checking if target exist
dotrm(){
    local arg
    local error_counter
    local success_counter
    local recursive
    local -a file_args
    local full_path
    local relative_path
    local expected_target
    local link_path
    local -a link_list
    local link
    local find_output
    local opt
    local prune_empty
    local directories_pruned
    local parent_dir

    # Check if argument specified
    if [[ $# -lt 1 ]] ; then
        error "No files specified"
        usage rm >&2
        return 1
    fi

    error_counter=0
    success_counter=0
    recursive=false
    prune_empty=false
    directories_pruned=0

    # Parse option for recursive
    for opt in "$@"; do
        case "$opt" in
            -r|--recursive )
                recursive=true
                ;;
            -p|--prune)
                prune_empty=true
                ;;
            -*)
                error "Unsupported option '$opt'"
                usage rm >&2
                return 1
                ;;
            * ) file_args+=("$opt") ;;
        esac
    done

    # Check if argument specified
    if [[ "${#file_args[@]}" -eq 0 ]]; then
        error "No files specified"
        usage rm >&2
        return 1
    fi

    # Main loop for argument
    for arg in "${file_args[@]}"; do

        # Skip unaccountable input files
        # Check if file is valid
        if ! full_path=$(realpath -s "$arg" 2>/dev/null); then
            error "Unable to resolve path: $arg"
            (( error_counter += 1 ))
            continue
        # check if file exist, dangling symlinks are acceptable
        elif [[ ! -e "$full_path" && ! -L "$full_path" ]] ; then
            error "'$arg' Does not exist"
            (( error_counter += 1 ))
            continue
        # reject files outside users HOME directory
        elif [[ "$full_path" != "$HOME"/* ]] ; then
            error "'$arg' path is outside HOME"
            (( error_counter += 1 ))
            continue
        fi

        # Create variable contain a list of the links pointing to dotfiles directory
        # If $arg is a single file/link, $link_list will be array with only that one argument
        if [[ -L "$full_path" ]]; then
            link_list=("$full_path")

            # # verbose validation
            # echo "Found link: $link_list"

        # If $arg is a directory, $link_list will contain an array with all links
        elif [[ -d "$full_path" ]]; then
            # Create temp file for find output to handle errors
            if ! find_output=$(mktemp); then
                error "Unable to create temporary file"
                (( error_counter += 1 ))
                continue
            fi

            # Place output of find inside $link_list variable as array
            if [[ "$recursive" == true ]]; then
                if find "$full_path" -type l -lname "$dots_dir/*" -print0 > "$find_output"; then
                    if ! command mapfile -d '' -t link_list < "$find_output"; then
                        error "Unable to write an array of found symlinks"
                        (( error_counter += 1 ))
                        # Delete previously created temp file
                        if ! command rm -f -- "$find_output"; then
                            error "Unable to delete temporary file"
                            (( error_counter += 1 ))
                            continue
                        fi
                        continue
                    fi
                else
                    error "Unable to search directory: $full_path"
                    rm -f -- "$find_output"
                    (( error_counter += 1 ))
                    continue
                fi
            else
                if find "$full_path" -maxdepth 1 -type l -lname "$dots_dir/*" -print0 > "$find_output"; then
                    if ! command mapfile -d '' -t link_list < "$find_output"; then
                        error "Unable to write an array of found symlinks"
                        (( error_counter += 1 ))
                        # Delete previously created temp file
                        if ! command rm -f -- "$find_output"; then
                            error "Unable to delete temporary file"
                            (( error_counter += 1 ))
                            continue
                        fi
                        continue
                    fi
                else
                    error "Unable to search directory: $full_path"
                    rm -f -- "$find_output"
                    (( error_counter += 1 ))
                    continue
                fi
            fi

            # Delete previously created temp file
            if ! command rm -f -- "$find_output"; then
                error "Unable to delete temporary file"
                (( error_counter += 1 ))
                continue
            fi

            # # Verbose validation
            # echo "full path $full_path"
            # echo "dots dir: $dots_dir"
            # for i in "${link_list[@]}"; do
            #     echo "Found of links: $i"
            # done
            # Check if there any link stored
            if (( "${#link_list[@]}" == 0 )); then
                error "'$arg' doesn't contain links to dotfiles"
                (( error_counter += 1 ))
                continue
            fi
        else
            error "'$arg' is not acceptable argument"
            echo "Only symlink or directory accepted"
            (( error_counter += 1 ))
            continue
        fi


        # Actually doing something with link
        for link in "${link_list[@]}"; do
            relative_path=${link#"$HOME/"}
            expected_target="$dots_dir"/"$relative_path"
            link_path=$(readlink "$link")

            # # Verbose validation
            # echo "Link: $link"
            # echo "Link path: $link_path"
            # echo "Expected target: $expected_target"

            # check if link leads to its dotfiles object
            if [[ "$link_path" != "$expected_target" ]]; then
                error "'$relative_path' not leads to its expected object inside dotfiles"
                (( error_counter += 1 ))
                continue
            fi

            # Delete link
            if command rm -- "$link"; then
                echo "'$link' removed successfully"
                (( success_counter += 1 ))

                # Delete empty parent directory of the file
                # Only if prompted directory, its not $HOME and don't delete patent of that directory
                if [[ "$prune_empty" == true && -d "$full_path" && ! -L "$full_path" ]]; then
                    parent_dir="$(dirname "$link")"
                    while [[ "$parent_dir" == "$full_path" || "$parent_dir" == "$full_path"/* ]]; do
                        rmdir -- "$parent_dir" 2>/dev/null || break
                        (( directories_pruned += 1 ))
                        parent_dir="$(dirname "$parent_dir")"
                    done
                fi

            else
                error "Unable to remove: $link"
                (( error_counter += 1 ))
                continue
            fi
        done

    done

    # Summary
    echo "Links removed: $success_counter"
    echo "Links can't be removed: $error_counter"
    if [[ "$prune_empty" == true ]]; then
        echo "Directories pruned: $directories_pruned"
    fi

    if [[ "$error_counter" -gt 0 ]] ; then
        return 1
    else
        return 0
    fi
}

### 'clone' function
# It gets git repo url and clones it to "$dots_dir"
# Useful for user to not create this directory manually
# If 'git' not installed or '$dots_dir' not empty, in either way it will refuse to work
dotclone(){
    local url

    url="$1"

    # Check if url provided
    if [[ -z "$url" ]]; then
        error "Repository not provided"
        usage clone >&2
        return 1
    # Check if there exactly one parameter
    elif [[ "$#" -ne 1 ]]; then
        error "Exactly one parameter accepted"
        usage clone >&2
        return 1
    # Check if Git installed
    elif ! command -v git >/dev/null; then
        error "Git not installed. Please, install it first"
        return 1
    # Check id $dots_dir exist bit it is not directory
    elif [[ ( -e "$dots_dir" || -L "$dots_dir" ) && ! -d "$dots_dir" ]]; then
        error "'$dots_dir' already exist, but it's not a directory"
        return 1
    elif [[ -d "$dots_dir" ]]; then
        # Check if its a git repo
        if is_git_repo; then
            # Check if there remote with provided URL
            if is_url_in_remote; then
                error "'$url' is already cloned"
                echo "You may want to use 'tildlin pull' to update it"
                return 1
            else
                error "'$dots_dir' is a git repository but it doesn't have remote with provided url"
                return 1
            fi

        # Check if "$dots_dir" is exist and its empty
        elif [[ -n "$(find "$dots_dir" -mindepth 1 -maxdepth 1 -print -quit)" ]]; then
            error "$dots_dir is not empty"
            return 1
        fi
    fi

    # Perform clone
    if command git clone -- "$url" "$dots_dir"; then
        echo "Success: Cloned to $dots_dir"
        echo "You can now apply cloned files by one or by directory"
        echo "To do it use 'tildlin apply' followed by file name or directory and path relative to their location inside $HOME"
        return 0
    else
        error "Unable to clone repository"
        return 1
    fi
}

# pull changes from remote
# Weary basic and limited functionality, but it always works with $dots_dir only
#If user more, hey always can go and do whatever they want by hand
dotpull(){

    # Don't accept any arguments
    if [[ "$#" -ne 0 ]]; then
        error "Too many arguments"
        usage pull >&2
        return 1
    # Check if Git installed
    elif ! command -v git >/dev/null; then
        error "Git not installed. Please, install it first"
        return 1
    # Check if $dest_dir exist
    elif ! [[ -d "$dots_dir" ]]; then
        error "Destination directory do not exist"
        echo "Use 'tildlin clone <URL>' to clone git repository"
        return 1
    fi

    if is_git_repo; then
        # Fetch then pull
        if command git -C "$dots_dir" fetch --all; then
            if command git -C "$dots_dir" pull  --ff-only; then
                echo "Success: Repository updated."
                echo "You can apply files now."
                echo "Use 'tildlin apply <path/to/file>'"
                return 0
            else
                error "Unable to pull from remote."
                return 1
            fi
        else
            error "Unable to fetch changes from remote."
            return 1
        fi
    else
        error "Not a Git repository: $dots_dir"
        return 1
    fi

}

# push changes to remote
# Weary basic and limited functionality, but it always works with $dots_dir only
# If user want more, they always can go and do whatever they want by hand
dotpush(){
    local commit_msg
    local unpushed

    # --- Argument verification ---
    # Don't accept any arguments
    if [[ "$#" -gt 1 ]]; then
        error "Too many arguments"
        usage push >&2
        return 1
    # Check if Git installed
    elif ! command -v git >/dev/null; then
        error "Git not installed. Please, install it first"
        return 1
    # Check if $dest_dir exist
    elif ! [[ -d "$dots_dir" ]]; then
        error "Destination directory do not exist"
        echo "Use 'tildlin clone <URL>' to clone git repository"
        return 1
    # Check if its a git repository
    elif ! is_git_repo; then
        error "Not a Git repository: $dots_dir"
        return 1
    fi

    # --- Git operations ---
    commit_msg="${1:-TildLin auto-commit $(date '+%Y-%m-%d %H:%M:%S')}"

    # Stage all changes
    git -C "$dots_dir" add -A
    if ! git -C "$dots_dir" diff --cached --quiet; then
        git -C "$dots_dir" commit -m "$commit_msg" || return 1
    else
        echo "No new changes to commit."
    fi

    # Check if local branch is ahead of upstream (unpushed commits exist)
    if ! unpushed="$(git -C "$dots_dir" rev-list --count "@{u}..HEAD" 2>/dev/null)"; then
        # Fallback if the local branch has no upstream tracking branch configured yet
        echo "Warning: No upstream configured; attempting push..."
        git -C "$dots_dir" push || return 1
    elif [[ "$unpushed" -gt 0 ]]; then
        echo "Pushing $unpushed unpushed commit(s)..."
        git -C "$dots_dir" push || return 1
    else
        echo "Everything is already up to date with remote."
    fi
}

# General convenience command to use git directly inside "$dots_dir" without changing into it
# uses simply uses git inside and all arguments passes into it
dotgit(){
    # The first argument must be a git command, not a global option (-C, -c, --git-dir...)
    if [[ $# -eq 0 || $1 == -* ]]; then
        usage dotgit >&2
        return 2
    fi

    (
        # Drop inherited GIT_DIR, GIT_WORK_TREE, GIT_INDEX_FILE, etc.
        unset "$(git rev-parse --local-env-vars)"

        git -C "$dots_dir" --git-dir="$dots_dir/.git" --work-tree="$dots_dir" "$@"
    )
}

# usage and help messages
# Print general or command-specific usage
usage(){
    case "${1:-}" in
        adopt)
            cat <<'EOF'
Usage: tildlin adopt <path>...

Move files or directories from HOME into the managed dotfiles
directory and create symlinks at their original locations.

Existing managed destinations are never overwritten.

Examples:
  tildlin adopt ~/.bashrc
  tildlin adopt ~/.config/nvim
  tildlin adopt ~/.config/nvim/*.lua
EOF
            ;;
        restore)
            cat <<'EOF'
Usage: tildlin restore <path>...

Replace managed symlinks in HOME with their original files or
directories and remove those objects from the managed directory.

Only symlinks pointing to their expected managed locations are accepted.

Examples:
  tildlin restore ~/.bashrc
  tildlin restore ~/.config/nvim
EOF
            ;;
        apply)
            cat <<'EOF'
Usage: tildlin apply [options] <path>...

Create symlinks in HOME for objects stored in the managed directory.
Paths may be relative to HOME or absolute paths inside HOME.

Options:
  -b, --backup       Back up conflicting objects before replacing them
  -r, --recursive    Apply directory contents recursively
  -d=N, --depth=N    Set recursion depth; 0 means unlimited

Recursion defaults to depth 1 when -r is used without --depth.
Directories at the depth limit are linked as whole directories.
Existing destinations are skipped unless --backup is enabled.

Examples:
  tildlin apply .bashrc
  tildlin apply .config/nvim
  tildlin apply -r .config/nvim
  tildlin apply --depth=2 .config
  tildlin apply --backup .config/kitty/kitty.conf
EOF
            ;;
        rm|remove)
            cat <<'EOF'
Usage: tildlin rm [options] <path>...
       tildlin remove [options] <path>...

Remove symlinks pointing to their expected managed dotfiles.
Managed files and directories themselves are not deleted.

When a directory is provided, only matching symlinks are removed.

Options:
  -r, --recursive    Search subdirectories recursively
  -p, --prune        Remove empty parent directories within the
                     specified directory after removing links

Examples:
  tildlin rm ~/.bashrc
  tildlin rm ~/.config
  tildlin rm -r ~/.config
  tildlin rm -r -p ~/.config/nvim
EOF
            ;;
        clone)
            cat <<'EOF'
Usage: tildlin clone <git-repo-url>

Clone a Git repository into the managed dotfiles directory.

Examples:
  tildlin clone https://example.com/user/dotfiles.git
  tildlin clone git@example.com:user/dotfiles.git
EOF
            ;;
        pull)
            cat <<'EOF'
Usage: tildlin pull

Fetch all Git remotes and update the managed dotfiles repository
using a fast-forward-only pull.

This command accepts no additional arguments.
EOF
            ;;
        push)
            cat <<'EOF'
Usage:
  tildlin push
  tildlin push <commit message>


Add, commit and push changes from the managed dotfiles repository to
its configured Git remote.

This command stage and commit changes and accepts commit message optionaly,
if not provided, auto-commit message with timestamp will be used.
EOF
            ;;
        dotgit)
            cat <<'EOF'
Usage: tildlin git <command> [args...]

Run any Git command inside the managed dotfiles directory, without
having to change into it.

The command and its arguments are passed to Git unchanged. Relative
paths are resolved from the dotfiles directory, not from your current
directory.

Git options placed before the command (such as -C, -c or --git-dir)
are not accepted.

Examples:
  tildlin git status
  tildlin git log --oneline -n 10
  tildlin git diff
  tildlin git add .bashrc
  tildlin git commit -m "Update bash aliases"
  tildlin git restore .bashrc
EOF
            ;;
        "")
            cat <<'EOF'
tildlin - manage dotfiles using symlinks within HOME

Usage:
  tildlin <command> [options] [arguments]
  tildlin help [command]
  tildlin -h
  tildlin --help

Commands:
  adopt       Move HOME files into managed storage and link them
  restore     Restore managed symlinks to regular files/directories
  apply       Create symlinks for managed dotfiles in HOME
  rm, remove  Remove managed symlinks from HOME
  clone       Clone a dotfiles Git repository into managed storage
  pull        Update the managed Git repository
  push        Push committed changes to the Git remote
  git         Use all git functionality directly inside managed storage
  help        Show general or command-specific help

Managed directory:
  ~/.local/share/tildlin/dotfiles

Backup directory:
  ~/.local/share/tildlin/dotfiles_backup

Examples:
  tildlin adopt ~/.bashrc
  tildlin apply .bashrc
  tildlin apply -r .config/nvim
  tildlin rm -r -p ~/.config/nvim
  tildlin help apply

Run 'tildlin help <command>' for detailed command usage.
EOF
            ;;
        *)
            error "Unknown command: '$1'"
            printf "Run 'tildlin help' to see available commands.\n" >&2
            return 1
            ;;
    esac
}

# Make sure $HOME is set
if [[ -z "$HOME" ]]; then
    error "HOME is not set. Unable to run outside HOME."
    exit 1
fi

# Check if at least one argument exist
if [[ $# -lt 1 ]] ; then
    usage >&2
    exit 1
fi

# Main script execution and function calling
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
    rm|remove)
        shift
        dotrm "$@" || exit $?
        ;;
    clone)
        shift
        dotclone "$@" || exit $?
        ;;
    pull)
        shift
        dotpull "$@" || exit $?
        ;;
    push)
        shift
        dotpush "$@" || exit $?
        ;;
    git)
        shift
        dotgit "$@" || exit $?
        ;;
    help|-h|--help)
        shift

        if [[ $# -gt 1 ]]; then
            error "Too many arguments for help"
            usage >&2
            exit 1
        fi

        usage "${1:-}" || exit $?
        ;;
    *)
        error "Not supported command '$1'"
        printf "Run 'tildlin help' to see available commands.\n" >&2
        exit 1
esac
