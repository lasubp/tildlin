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

dots_dir="$HOME"/dotfiles-test
dots_backup_dir="$HOME"/dotfiles_backup

#####
# Helper functions
##### =========================

# Pass errors to stderr, better way to show error messages
error() {
    echo "Error: $*" >&2
}

# Check if $dots_dir is a repo and get its url's remote name
is_git_repo(){
    local configured

    if command git -C "$dots_dir" rev-parse --is-inside-work-tree; then
        # Check if provided URL is in remote
        while IFS= read -r remote; do
            while IFS= read -r configured; do
                if [[ "$configured" == "$url" ]]; then
                    printf '%s\n' "$remote"
                    return 0
                fi
            done < <(
                {
                    git -C "$dots_dir" remote get-url --all "$remote"
                    git -C "$dots_dir" remote get-url --push --all "$remote"
                } | sort -u
            )
        done < <(git remote)
        # printf 'URL not found in configured remotes\n'
        return 1
    else
        return 1
    fi
}

##### =========================
# End of helper functions
#####


inspect(){
    # Check if argument spesified
    if [[ $# -lt 1 ]] ; then
        error "no files spesified"
        return 1
    fi

    local error_counter=0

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
            (( error_counter += 1 ))
            continue
        fi

        echo "Original: $inspect_path"
        echo "Absolute: $(realpath "$inspect_path")"
    done

    return "$error_counter"
}

# get relative path of the provided file
relative_path(){
    local object
    local full_path
    local in_home
    local error_counter

    # Check if argument spesified
    if [[ $# -lt 1 ]] ; then
        error "no files spesified"
        return 1
    fi

    error_counter=0
    for object in "$@" ; do
        if ! full_path=$(realpath "$object"); then
            error "cannot resolve path: $object"
            (( error_counter += 1 ))
            continue
        elif ! [[ -e "$full_path" ]] ; then
            error "$object does not exist"
            (( error_counter += 1 ))
            continue
        elif [[ "$full_path" == "$HOME" ]] ; then
            echo "."
        elif [[ "$full_path" == "$HOME"/* ]] ; then
            in_home=${full_path#"$HOME/"}
            echo "$in_home"
        elif [[ "$full_path" != "$HOME"/* ]] ; then
            error "$object path is outside HOME"
            (( error_counter += 1 ))
            continue
        fi

    done

    if [[ error_counter -gt 0 ]] ; then
        return 1
    fi
}

# Move files or folders to dotfiles directory
# automatially place symlink on their places
adopt(){
    local arg
    local full_path
    local relative_path
    local error_counter
    local dest_path
    local success_counter

    # Check if argument spesified
    if [[ $# -lt 1 ]] ; then
        error "no files spesified"
        return 1
    fi

    error_counter=0
    success_counter=0

    # Print remaining arguments
    for arg in "$@" ; do

        # Validate arg. Skip all unaceptable files
        # check if file is exist without folowing symlinks (dangling symlincs are accepted)
        if ! full_path=$(realpath -s "$arg") || {
        error "Unable to read symlink: $link"
        (( error_counter += 1 ))
        continue
        }; then
            error "Can not resolve path: $arg"
            (( error_counter += 1 ))
            continue
        # check if file exist, dangling symlinks are accptable
        elif [[ ! -e "$full_path" && ! -L "$full_path" ]] ; then
            error "$arg Does not exist"
            (( error_counter += 1 ))
            continue
        # detect if its a users HOME directory
        elif [[ "$full_path" == "$HOME" ]] ; then
            error "Can not adopt HOME direcroty"
            (( error_counter += 1 ))
            continue
        # reject files outside users HOME directory
        elif [[ "$full_path" != "$HOME"/* ]] ; then
            error "$arg path is outside HOME"
            (( error_counter += 1 ))
            continue
        # reject dotfiles directory and it contains
        elif [[ "$full_path" == "$dots_dir" || "$full_path" == "$dots_dir"/* ]] ; then
            error "Can not adopt dotfiles directory"
            (( error_counter += 1 ))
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
            error "$dest_path already exist"
            (( error_counter += 1 ))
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
                    error "Can't create symlink"
                    if ! mv -- "$dest_path" "$full_path" ; then
                        echo "Critical error: couldn't restore $arg"
                        echo "Orifinal location: $full_path"
                        echo "Curent location: $dest_path"
                    fi
                    (( error_counter +=1 ))
                    continue
                fi
            else
                error "Can't move $arg to dotfiles directory"
                (( error_counter += 1 ))
                continue
            fi
        else
            error "can\`t create destination directory for $arg"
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

        # Check if argument spesified
    if [[ $# -lt 1 ]] ; then
        error "No files spesified"
        return 1
    fi

    error_counter=0
    success_counter=0

    for arg in "$@"; do

        # Skip unaccptable input files
        # Check if file is valid
        if ! full_path=$(realpath -s "$arg") || {
        error "Unable to read symlink: $link"
        (( error_counter += 1 ))
        continue
        }; then
            error "Can not resolve path: $arg"
            (( error_counter += 1 ))
            continue
        # check if file exist, dangling symlinks are accptable
        elif [[ ! -e "$full_path" && ! -L "$full_path" ]] ; then
            error "$arg Does not exist"
            (( error_counter += 1 ))
            continue
        # reject files outside users HOME directory
        elif [[ "$full_path" != "$HOME"/* ]] ; then
            error "$arg path is outside HOME"
            (( error_counter += 1 ))
            continue
        fi

        relative_path=${full_path#"$HOME/"}
        expected_target="$dots_dir"/"$relative_path"

        # Link validation
        # check if its a symlink and create variable link_path
        if ! link_path=$(readlink "$full_path"); then
            error "$arg is not a symlink"
            (( error_counter += 1 ))
            continue
        # check if link leads to its dotfiles object
        elif [[ "$link_path" != "$expected_target" ]]; then
            error "$arg not leads to its expected object inside dotfiles"
            (( error_counter += 1 ))
            continue
        elif [[ ! -e "$link_path" && ! -L "$link_path" ]]; then
            error "Sorce file for $arg does not exist"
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
            # move ofriginal file on place of the symlink
            if mv -- "$link_path" "$full_path"; then
                echo "Success, $arg was restored"
                (( success_counter += 1 ))
            else
                error "Could not restore: $arg"
                # Attempt to restore link
                if ! ln -s -- "$link_path" "$full_path"; then
                    echo "Critical error: couldn't restore symlink for $arg"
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
    local -a file_args=()
    local line

    error_counter=0
    success_counter=0
    time_stamp=$(date +%Y-%m-%d-%H%M%S)
    backup_limit=10
    perform_backup=false

    # Check if argument spesified
    if [[ $# -lt 1 ]] ; then
        error "No files spesified"
        return 1
    fi

    # Parse option for backup
    for opt in "$@"; do
        case "$opt" in
            -b|--backup )
                perform_backup=true
                current_backup_dir="$dots_backup_dir"/"$time_stamp"

                # Make sure $dots_backup_dir is configured
                if [[ -z "$dots_backup_dir" ]]; then
                    error "Directory for dotfile backups is not configured"
                    exit 1
                fi

                # number of existing backups
                if mkdir -p -- "$dots_backup_dir"; then
                    backup_count=$(find "$dots_backup_dir" -maxdepth 1 -type d -regex "*./[0-9]{4}-[0-9]{2}-[0-9]{2}-[0-9]{6}" | wc -l)
                else
                    error "Can't create directory for backups: $dots_backup_dir"
                    echo "Automatic backups are impossible"
                    perform_backup=false
                    (( error_counter += 1 ))
                    continue
                fi
                ;;
            * ) file_args+=("$opt") ;;
        esac
    done

    # main function loop
    for arg in "${file_args[@]}"; do
        dots_path="$dots_dir/$arg"
        in_home="$HOME/$arg"

        ### Verbose file validation
        # echo "Dotfiles location: $dots_path"
        # echo "In HOME location: $in_home"

        # Skip unacceptable input files
        # check if file exist inside DOTFIES, dangling symlinks are acceptable
        if [[ ! -e "$dots_path" && ! -L "$dots_path" ]]; then
            error "$arg dotfile not exist"
            (( error_counter += 1 ))
            continue
        # check if there already link in HOME pointing to coresponding dotfiles location
        elif [[ -L "$in_home" && "$(readlink "$in_home")" == "$dots_path" ]]; then
            echo "Alredy applied: $arg"
            (( error_counter += 1 ))
            continue
        # check if it exists at coresponding location in HOME
        elif [[ -e "$in_home" || -L "$in_home" ]]; then
            # Perform backup if set
            if [[ "$perform_backup" == true ]]; then

                # Delete oldest backup dir if total count of backups is higher then $backup_limit
                while [[ "$backup_count" -ge "$backup_limit" ]]; do
                    # Get oldest
                    IFS= read -r -d $'\0' line < <(find "$dots_backup_dir" -maxdepth 1 -type d -regex "*./[0-9]{4}-[0-9]{2}-[0-9]{2}-[0-9]{6}" -printf '%T@ %p\0' 2>/dev/null | sort -z -n)
                    oldest_backup="${line#* }"
                    # prevent invalid deletion atempt
                    if [[ -z "$oldest_backup" ]]; then
                        error "Can't identify oldest backup"
                        (( error_counter += 1 ))
                        continue
                    fi
                    # Deleting waht get before
                    if ! rm -rf "$oldest_backup"; then
                        error "Can't delete oldest backup: $oldest_backup"
                        echo "Backup count is higher than limit"
                        echo "Resolve this problem to create new backup"
                        (( error_counter += 1 ))
                        # applies to the parrent loop, will not proseed with currnt working file
                        continue
                    else
                        echo "Deleted odest backup which was ower the limit: $oldest_backup"
                        ((backup_count--))
                    fi
                done

                # Create backup dir if not exist
                if ! [[ -d "$current_backup_dir" ]]; then
                    if mkdir -p "$current_backup_dir"; then
                        echo "Created backup dir: $current_backup_dir"
                    else
                        error "Can't create directory for backups"
                        (( error_counter += 1 ))
                        continue
                    fi
                fi

                # Move file to backup location
                if [[ -e "$current_backup_dir" ]]; then
                    if mkdir -p "$(dirname "$current_backup_dir"/"$arg")"; then
                        if mv -- "$in_home" "$current_backup_dir"/"$arg"; then
                            echo "$arg backedup"
                        else
                            error "Cant'preform bachup for: $arg"
                            (( error_counter += 1 ))
                            continue
                        fi
                    else
                        error "Can't create parent dirctory for: $arg"
                        (( error_counter += 1 ))
                        continue
                    fi
                fi

            # Default behavior if no option set, throw an error_counter
            else
                error "$arg already exists at destination location"
                (( error_counter += 1 ))
                continue
            fi
        fi

        # Create symlink for dotfile in users HOME
        if mkdir -p -- "$(dirname "$in_home")"; then
            if ln -s -- "$dots_path" "$in_home"; then
                (( success_counter += 1 ))
            else
                error "Can't apply $arg"
                # If arg was backed up, attempt to restore
                if [[ -e "$current_backup_dir"/"$arg" || -L "$current_backup_dir"/"$arg" ]]; then
                    if ! mv -- "$current_backup_dir/$arg" "$in_home"; then
                        echo "Critical error: Can't restore from backup: $arg"
                        echo "Current location: $current_backup_dir/$arg"
                        (( error_counter += 1 ))
                        continue
                    else
                        echo "Restored from backup $arg"
                        (( success_counter += 1 ))
                        # Delete current backup directory if it empty
                        if [[ -z "$(find "$current_backup_dir" -mindepth 1 -maxdepth 1 -print -quit)" ]]; then
                            if rm -rf -- "$current_backup_dir"; then
                                echo "Current backup directory is empty, it will be deleted"
                            else
                                error "Current backup directory is empty but can't be deleted automatiacally: $current_backup_dir"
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
            error "Can't create directory for $arg"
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

### rm fumction
# Safe way to auromatically remove symlinks pointing to dotfiles directory
# sould be able to remove symlink only if its pointing to the dotfiles target
# no matter if it danggling even
# If provided directory, will find there symlinks for dotfiles and remove only them
# So, like 'restore' function, but without restoring and checking if target exist
dotrm(){
    local arg
    local error_counter
    local success_counter
    local full_path
    local relative_path
    local expected_target
    local link_path
    local -a link_list
    local link
    local find_output

    # Check if argument spesified
    if [[ $# -lt 1 ]] ; then
        error "No files spesified"
        return 1
    fi

    error_counter=0
    success_counter=0

    # Main loop for argument
    for arg in "$@"; do

        # Skip unaccptable input files
        # Check if file is valid
        if ! full_path=$(realpath -s "$arg"); then
            error "Can not resolve path: $arg"
            (( error_counter += 1 ))
            continue
        # check if file exist, dangling symlinks are accptable
        elif [[ ! -e "$full_path" && ! -L "$full_path" ]] ; then
            error "$arg Does not exist"
            (( error_counter += 1 ))
            continue
        # reject files outside users HOME directory
        elif [[ "$full_path" != "$HOME"/* ]] ; then
            error "$arg path is outside HOME"
            (( error_counter += 1 ))
            continue
        fi

        # Create variable conainintg a list of the links pointing to dotfiles directory
        # If $arg is a single file/link, $link_list will be array with only that one argument
        if [[ -L "$full_path" ]]; then
            link_list=("$full_path")

            # # verbose validation
            # echo "Found link: $link_list"

        # If $arg is a directory, $link_list will contain an array with all links
        elif [[ -d "$full_path" ]]; then
            # Crate temp file for find output to handle errors
            if ! find_output=$(mktemp); then
                error "Unable to create temporary file"
                (( error_counter += 1 ))
                continue
            fi

            # Place output of find inside $link_list variable as array
            if find "$full_path" -type l -lname "$dots_dir/*" -print0 > "$find_output"; then
                if ! command mapfile -d '' -t link_list < "$find_output"; then
                    error "Unable to write an array of found symlinks"
                    (( error_counter += 1 ))
                    continue
                fi
            else
                error "Unable to search directory: $full_path"
                rm -f -- "$find_output"
                (( error_counter += 1 ))
                continue
            fi

            # Delete previously created temp file
            if ! command rm -f -- "$find_output"; then
                error "Unable to delete tmporary file"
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
                error "$arg dont contain links to dotfiles"
                (( error_counter += 1 ))
                continue
            fi
        else
            error "$arg is not acceptable argument"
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
            # echo "Ecpected target: $expected_target"

            # check if link leads to its dotfiles object
            if [[ "$link_path" != "$expected_target" ]]; then
                error "$relative_path not leads to its expected object inside dotfiles"
                (( error_counter += 1 ))
                continue
            fi

            # Delete link
            if command rm -- "$link"; then
                echo "$link removed succesfully"
                (( success_counter += 1 ))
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

    if [[ "$error_counter" -gt 0 ]] ; then
        return 1
    else
        return 0
    fi
}

### 'clone' function
# It gets git repo url and clones it to "$dots_dir"
# Usewfull for user to not create this directory manually
# If 'git' not installd or '$dots_dir' not empty, in eithe rway it will refuse to work
dotclone(){
    local url

    url="$1"

    # Check if url provided
    if [[ -z "$url" ]]; then
        error "Repository not provided"
        echo "Usage: $0 clone <git-repo-url>"
        return 1
    # Check if there exactly one parameter
    elif [[ "$#" -ne 1 ]]; then
        error "Only one paremeter accepted"
        echo "Usage: $0 clone <git-repo-url>"
        return 1
    # Check if Git installed
    elif ! command -v git >/dev/null; then
        error "Git not installed. Please, install it first"
        return 1
    # Check id $dots_dir exist bit it is not directory
    elif [[ -e "$dots_dir" && ! -d "$dots_dir" ]]; then
        error "'$dots_dir' already exist, but it's not a directory"
        return 1
    elif [[ ! -e "$dots_dir" || -L "$dots_dir" ]]; then
        error "'$dots_dir' is a danglind symlink. Please remove or fix it"
    elif [[ -d "$dots_dir" ]]; then
        # Check if its a git repo
        if is_git_repo; then
            if ! [[ -z "$remote" ]]; then
                error "'$url' is already clonned"
                echo "You may want to use '$0 pull' to update it"
                return 1
            else
                error "$dots_dir' is a git reposetory but it don't have remote with provided url"
                return 1
            fi

        # Ceck if "$dots_dir" is exist and its empty
        elif [[ -n "$(find "$dots_dir" -mindepth 1 -maxdepth 1 -print -quit)" ]]; then
            echo "Erro: $dots_dir is not empty"
            return 1
        fi
    fi

    # Perform clone
    if command git clone -- "$url" "$dots_dir"; then
        echo "Success: Clonned to $dots_dir"
        echo "You can now apply clonned files by one or by directory"
        echo "To do it use '$0 apply' folowed by file name or directory and path relatime to their location inside $HOME"
        return 0
    else
        error "Unable to clone reposetory"
        return 1
    fi
}

# pull changes from remote
# Weary basic and limited functionality, but it allways works with $dots_dir only
#If user more, hey allways can go and do whatever they want by hand
dotpull(){

    # Dont accept any arguments
    if [[ "$#" -ne 0 ]]; then
        error "Too many arguments"
        return 1
    # Check if Git installed
    elif ! command -v git >/dev/null; then
        error "Git not installed. Please, install it first"
        return 1
    # Check if $dest_dir exist
    elif ! [[ -d "$dots_dir" ]]; then
        error "Destination directory do not exist"
        echo "Use '$0 clone <URL>' to clone git reposetory"
        return 1
    fi

    if [[ -d "$dots_dir/.git" ]]; then
        # Fetch then pull
        if command git -C "$dots_dir" fetch --all; then
            if command git -C "$dots_dir" pull  --ff-only; then
                echo "Success: Repository updated."
                echo "You can apply files now."
                echo "Use '$0 apply <path/to/file>"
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
        error "Not a Git reposetory: $dots_dir"
        return 1
    fi


}

# Make sure $dots_dir is configured
if [[ -z "$dots_dir" ]]; then
    error "Dotfiles directory is not configured"
    exit 1
fi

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
    *)
        error "Not supported parameter"
        exit 1
esac
