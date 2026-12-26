#!/bin/bash
#
# Test suite for tildlin.
#
# Usage:
#   ./test_tildlin.sh [path-to-tildlin] [name-filter]
#
# Examples:
#   ./test_tildlin.sh ./tildlin            # run everything
#   ./test_tildlin.sh ./tildlin apply      # run only tests whose name contains "apply"
#
# Every test runs in its own throw-away HOME under a temp directory, so your
# real files are never touched. Requires: bash 4+, GNU coreutils/findutils, git >= 2.28.

# shellcheck disable=SC2329,SC2317  # t_* tests are invoked dynamically by the runner

TILDLIN_ARG="${1:-./tildlin}"
FILTER="${2:-}"

if [[ ! -f "$TILDLIN_ARG" ]]; then
    echo "tildlin script not found: $TILDLIN_ARG" >&2
    exit 2
fi
TILDLIN="$(realpath "$TILDLIN_ARG")"

TMP_ROOT="$(realpath "$(mktemp -d)")"
trap 'rm -rf "$TMP_ROOT"' EXIT

# Allow commits and keep git away from any real config
export GIT_AUTHOR_NAME=tester GIT_AUTHOR_EMAIL=tester@example.com
export GIT_COMMITTER_NAME=tester GIT_COMMITTER_EMAIL=tester@example.com
export GIT_CONFIG_NOSYSTEM=1

#####
# Helpers (names must not start with "t_", that prefix marks test cases)
#####

new_env() {
    TEST_ROOT="$(mktemp -d "$TMP_ROOT/t.XXXXXX")"
    export HOME="$TEST_ROOT/home"
    mkdir -p "$HOME"
    DOTS="$HOME/.local/share/tildlin/dotfiles"
    BK="$HOME/.local/share/tildlin/dotfiles_backup"
    cd "$HOME" || exit 2
}

# mkfile PATH CONTENT : create file with parents
mkfile() {
    mkdir -p "$(dirname "$1")"
    printf '%s' "$2" > "$1"
}

# mkdots RELPATH CONTENT : create file inside the managed directory
mkdots() {
    mkfile "$DOTS/$1" "$2"
}

# run ARGS... : run tildlin, result in $OUT (stdout+stderr) and $RC
run() {
    OUT="$("$TILDLIN" "$@" 2>&1 </dev/null)"
    RC=$?
}

fail() {
    echo "    FAIL: $*"
    FAILS=$((FAILS + 1))
}

assert_ok()      { [[ $RC -eq 0 ]] || fail "expected exit 0, got $RC. Output: $OUT"; }
assert_fails()   { [[ $RC -ne 0 ]] || fail "expected nonzero exit, got 0. Output: $OUT"; }
assert_out()     { [[ "$OUT" == *"$1"* ]] || fail "output does not contain '$1'. Output: $OUT"; }
assert_missing() { [[ ! -e "$1" && ! -L "$1" ]] || fail "$1 should not exist"; }
assert_regular() { [[ -f "$1" && ! -L "$1" ]] || fail "$1 should be a regular file"; }
assert_dir()     { [[ -d "$1" && ! -L "$1" ]] || fail "$1 should be a real directory"; }
assert_content() { [[ "$(<"$1")" == "$2" ]] || fail "$1 should contain '$2'"; }
assert_link_to() {
    [[ -L "$1" && "$(readlink "$1")" == "$2" ]] \
        || fail "$1 should be a symlink to $2 (is: $(readlink "$1" 2>/dev/null || echo 'not a link'))"
}
count_dirs() { find "$1" -mindepth 1 -maxdepth 1 -type d | wc -l; }

# Local "remote" with one commit on main, plus a working clone ($SEED) to push more
make_remote() {
    REMOTE="$TEST_ROOT/remote.git"
    SEED="$TEST_ROOT/seed"
    git init -q --bare -b main "$REMOTE"
    git init -q -b main "$SEED"
    mkfile "$SEED/.bashrc" "from-remote"
    git -C "$SEED" add -A
    git -C "$SEED" commit -q -m init
    git -C "$SEED" remote add origin "$REMOTE"
    git -C "$SEED" push -q origin main
}

# A three-level tree used by several tests
#   .config/nvim/init.lua
#   .config/nvim/lua/plugins.lua
#   .config/nvim/lua/deep/x.lua
mk_nvim_tree() {
    mkdots ".config/nvim/init.lua" "init"
    mkdots ".config/nvim/lua/plugins.lua" "plugins"
    mkdots ".config/nvim/lua/deep/x.lua" "x"
}

# No symlinks at all anywhere in HOME (nothing was applied)
assert_no_links() {
    [[ -z "$(find "$HOME" -type l -print -quit)" ]] || fail "no symlinks should exist in HOME, found: $(find "$HOME" -type l | head -n3 | tr '\n' ' ')"
}

# Helper: the opposite of assert_out
assert_not_out() {
    [[ "$OUT" != *"$1"* ]] || fail "output should not contain '$1'. Output: $OUT"
}

# Helper: three-level tree, fully applied (real directories nvim, lua, deep; three links)
#   .config/nvim/init.lua
#   .config/nvim/lua/plugins.lua
#   .config/nvim/lua/deep/x.lua
mk_applied_nvim_tree() {
    mkdots ".config/nvim/init.lua" "init"
    mkdots ".config/nvim/lua/plugins.lua" "plugins"
    mkdots ".config/nvim/lua/deep/x.lua" "x"
    run apply .config/nvim -d=0
    [[ $RC -eq 0 ]] || fail "setup: 'apply -d=0' failed: $OUT"
}


#####
# CLI basics
#####

t_cli_no_args() {
    run
    assert_fails
}

t_cli_unknown_command() {
    run frobnicate
    assert_fails
    assert_out "frobnicate"
}

t_cli_home_unset() {
    OUT="$(env -u HOME "$TILDLIN" adopt x 2>&1)"
    RC=$?
    assert_fails
    assert_out "HOME"
}

#####
# adopt
#####

t_adopt_file() {
    mkfile "$HOME/test/dir/file" "hello"
    run adopt test/dir/file
    assert_ok
    assert_link_to "$HOME/test/dir/file" "$DOTS/test/dir/file"
    assert_regular "$DOTS/test/dir/file"
    assert_content "$DOTS/test/dir/file" "hello"
}

t_adopt_absolute_path_other_cwd() {
    mkfile "$HOME/.vimrc" "set nu"
    cd /tmp || exit 2
    run adopt "$HOME/.vimrc"
    assert_ok
    assert_link_to "$HOME/.vimrc" "$DOTS/.vimrc"
}

t_adopt_directory() {
    mkfile "$HOME/.config/app/a" "A"
    mkfile "$HOME/.config/app/b" "B"
    run adopt .config/app
    assert_ok
    assert_link_to "$HOME/.config/app" "$DOTS/.config/app"
    assert_content "$DOTS/.config/app/a" "A"
    assert_content "$DOTS/.config/app/b" "B"
}

t_adopt_directory_trailing_slash() {
    mkfile "$HOME/.config/app/a" "A"
    run adopt .config/app/
    assert_ok
    assert_link_to "$HOME/.config/app" "$DOTS/.config/app"
}

t_adopt_spaces_in_name() {
    mkfile "$HOME/my dir/my file.conf" "spaced"
    run adopt "my dir/my file.conf"
    assert_ok
    assert_link_to "$HOME/my dir/my file.conf" "$DOTS/my dir/my file.conf"
    assert_content "$DOTS/my dir/my file.conf" "spaced"
}

t_adopt_rejects_bad_targets() {
    mkfile "$TEST_ROOT/outside" "x"
    mkdir -p "$DOTS"

    run adopt does-not-exist
    assert_fails

    run adopt "$TEST_ROOT/outside"
    assert_fails
    assert_regular "$TEST_ROOT/outside"

    run adopt "$HOME"
    assert_fails

    run adopt "$DOTS"
    assert_fails

    run adopt "$HOME/.local"
    assert_fails
    assert_dir "$HOME/.local"
}

t_adopt_refuses_when_destination_exists() {
    mkdots "file" "managed"
    mkfile "$HOME/file" "mine"
    run adopt file
    assert_fails
    assert_regular "$HOME/file"
    assert_content "$HOME/file" "mine"
    assert_content "$DOTS/file" "managed"
}

t_adopt_partial_failure_continues() {
    mkfile "$HOME/good" "1"
    run adopt missing good
    assert_fails
    assert_link_to "$HOME/good" "$DOTS/good"
}

t_adopt_symlinks_are_moved_unchanged() {
    mkdir -p "$HOME/d"
    ln -s ../nowhere "$HOME/d/rel"          # relative and dangling
    run adopt d/rel
    assert_ok
    assert_out "symlink"
    assert_link_to "$DOTS/d/rel" "../nowhere"   # target text untouched
    assert_link_to "$HOME/d/rel" "$DOTS/d/rel"
}

#####
# restore
#####

t_restore_file() {
    mkfile "$HOME/f" "data"
    run adopt f
    run restore f
    assert_ok
    assert_regular "$HOME/f"
    assert_content "$HOME/f" "data"
    assert_missing "$DOTS/f"
}

t_restore_directory() {
    mkfile "$HOME/.config/app/a" "A"
    run adopt .config/app
    run restore .config/app
    assert_ok
    assert_dir "$HOME/.config/app"
    assert_content "$HOME/.config/app/a" "A"
    assert_missing "$DOTS/.config/app"
}

t_restore_adopt_roundtrip_twice() {
    mkfile "$HOME/f" "data"
    run adopt f;   assert_ok
    run restore f; assert_ok
    run adopt f;   assert_ok
    assert_link_to "$HOME/f" "$DOTS/f"
}

t_restore_rejects_foreign_link() {
    mkfile "$TEST_ROOT/other" "o"
    ln -s "$TEST_ROOT/other" "$HOME/foreign"
    run restore foreign
    assert_fails
    assert_link_to "$HOME/foreign" "$TEST_ROOT/other"
}

t_restore_rejects_regular_file_and_outside() {
    mkfile "$HOME/plain" "p"
    run restore plain
    assert_fails
    assert_regular "$HOME/plain"

    mkfile "$TEST_ROOT/outside" "x"
    run restore "$TEST_ROOT/outside"
    assert_fails
}

#####
# apply
#####

t_apply_nested_file_on_clean_tree() {
    mkdots ".config/nvim/init.lua" "lua"
    run apply .config/nvim/init.lua
    assert_ok
    assert_link_to "$HOME/.config/nvim/init.lua" "$DOTS/.config/nvim/init.lua"
    assert_dir "$HOME/.config/nvim"
}

t_apply_directory() {
    mkdots ".config/nvim/init.lua" "lua"
    run apply .config/nvim
    assert_ok
    assert_link_to "$HOME/.config/nvim" "$DOTS/.config/nvim"
}

t_apply_directory_recursively() {
    mkdots ".config/nvim/init.lua" "lua"
    run apply .config/nvim -r
    assert_ok
    assert_link_to "$HOME/.config/nvim/init.lua" "$DOTS/.config/nvim/init.lua"
    assert_dir "$HOME/.config/nvim"
}

t_apply_empty_directory_recursively() {
    mkdir -p "$DOTS/.config/nvim" "lua"
    run apply .config/nvim -r
    assert_fails
    assert_missing "$HOME/.config/nvim"
    assert_out "Nothing"
}

t_apply_directory_recursively_with_already_applied_file() {
    mkdots ".config/nvim/init.lua" "lua"
    run apply .config/nvim -r; assert_ok
    run apply .config/nvim -r
    assert_ok
    assert_out "already applied"
}

t_apply_already_applied_directory_recursively() {
    mkdots ".config/nvim/init.lua" "lua"
    run apply .config/nvim; assert_ok
    run apply .config/nvim -r
    assert_ok
    assert_out "already applied"
}

t_apply_file_recursively() {
    mkdots ".config/nvim/init.lua" "lua"
    run apply .config/nvim/init.lua -r
    assert_ok
    assert_link_to "$HOME/.config/nvim/init.lua" "$DOTS/.config/nvim/init.lua"
}

t_apply_depth_invalid_value() {
    mkdots ".config/nvim/init.lua" "lua"
    run apply .config/nvim -d=abc
    assert_fails
    assert_missing "$HOME/.config/nvim/init.lua"
    assert_out "depth"
}

t_apply_recursive_deafault_depth() {
    mkdots ".config/nvim/init.lua"
    mkdots ".config/nvim/lua/plugins.lua" "plugins"
    run apply .config/nvim -r
    assert_ok
    assert_link_to "$HOME/.config/nvim/init.lua" "$DOTS/.config/nvim/init.lua"
    assert_link_to "$HOME/.config/nvim/lua" "$DOTS/.config/nvim/lua"
    assert_dir "$HOME/.config/nvim"
}

t_apply_recursive_depth_two() {
    mkdots ".config/nvim/init.lua" "lua"
    mkdots ".config/nvim/lua/plugins.lua" "plugins"
    run apply .config/nvim -d=2
    assert_ok
    assert_link_to "$HOME/.config/nvim/init.lua" "$DOTS/.config/nvim/init.lua"
    assert_link_to "$HOME/.config/nvim/lua/plugins.lua" "$DOTS/.config/nvim/lua/plugins.lua"
    assert_dir "$HOME/.config/nvim"
    assert_dir "$HOME/.config/nvim/lua"
}

t_apply_recursive_depth_order_dependense_2_to_1() {
    mkdots ".config/nvim/init.lua" "lua"
    mkdots ".config/nvim/lua/plugins.lua" "plugins"
    run apply .config/nvim -d=2 -r
    assert_ok
    assert_link_to "$HOME/.config/nvim/init.lua" "$DOTS/.config/nvim/init.lua"
    assert_link_to "$HOME/.config/nvim/lua/plugins.lua" "$DOTS/.config/nvim/lua/plugins.lua"
    assert_dir "$HOME/.config/nvim"
    assert_dir "$HOME/.config/nvim/lua"
}

t_apply_recursive_unlimited_depth() {
    mk_nvim_tree
    run apply .config/nvim -d=0
    assert_ok
    assert_link_to "$HOME/.config/nvim/init.lua" "$DOTS/.config/nvim/init.lua"
    assert_link_to "$HOME/.config/nvim/lua/plugins.lua" "$DOTS/.config/nvim/lua/plugins.lua"
    assert_link_to "$HOME/.config/nvim/lua/deep/x.lua" "$DOTS/.config/nvim/lua/deep/x.lua"
    assert_dir "$HOME/.config/nvim"
    assert_dir "$HOME/.config/nvim/lua"
    assert_dir "$HOME/.config/nvim/lua/deep"
}

t_apply_recursive_depth_one_same_as_default() {
    mk_nvim_tree
    run apply .config/nvim -d=1
    assert_ok
    assert_link_to "$HOME/.config/nvim/init.lua" "$DOTS/.config/nvim/init.lua"
    assert_link_to "$HOME/.config/nvim/lua" "$DOTS/.config/nvim/lua"
    assert_dir "$HOME/.config/nvim"
}

t_apply_recursive_depth_two_links_cutoff_directory() {
    mk_nvim_tree
    run apply .config/nvim -d=2
    assert_ok
    assert_link_to "$HOME/.config/nvim/lua/deep" "$DOTS/.config/nvim/lua/deep"
    assert_dir "$HOME/.config/nvim/lua"
    assert_regular "$HOME/.config/nvim/lua/deep/x.lua"   # reachable through the linked directory
}

t_apply_recursive_depth_deeper_than_tree() {
    mk_nvim_tree
    run apply .config/nvim -d=9
    assert_ok
    assert_link_to "$HOME/.config/nvim/init.lua" "$DOTS/.config/nvim/init.lua"
    assert_link_to "$HOME/.config/nvim/lua/plugins.lua" "$DOTS/.config/nvim/lua/plugins.lua"
    assert_link_to "$HOME/.config/nvim/lua/deep/x.lua" "$DOTS/.config/nvim/lua/deep/x.lua"
    assert_dir "$HOME/.config/nvim/lua/deep"
}

t_apply_recursive_option_order_r_then_d() {
    mk_nvim_tree
    run apply -r -d=2 .config/nvim
    assert_ok
    assert_link_to "$HOME/.config/nvim/lua/plugins.lua" "$DOTS/.config/nvim/lua/plugins.lua"
    assert_dir "$HOME/.config/nvim/lua"
}

t_apply_long_option_recursive() {
    mk_nvim_tree
    run apply --recursive .config/nvim
    assert_ok
    assert_link_to "$HOME/.config/nvim/lua" "$DOTS/.config/nvim/lua"
    assert_dir "$HOME/.config/nvim"
}

t_apply_long_option_depth() {
    mk_nvim_tree
    run apply --depth=2 .config/nvim
    assert_ok
    assert_link_to "$HOME/.config/nvim/lua/plugins.lua" "$DOTS/.config/nvim/lua/plugins.lua"
    assert_dir "$HOME/.config/nvim/lua"
}

# --- invalid input -------------------------------------------------------

t_apply_depth_rejects_bad_values() {
    mkdots ".config/nvim/init.lua" "lua"
    local v
    for v in "-d=" "-d=-1" "-d=1.5" "-d=2x" "--depth=" "--depth=abc"; do
        run apply .config/nvim "$v"
        assert_fails
        assert_out "depth"
    done
    assert_no_links
}

t_apply_depth_without_value_fails() {
    mkdots ".config/nvim/init.lua" "lua"
    run apply .config/nvim -d
    assert_fails
    assert_no_links
}

t_apply_recursive_without_files_fails() {
    run apply -r
    assert_fails
    assert_out "No files"
}

t_apply_recursive_not_managed() {
    run apply -r nothing-here
    assert_fails
    assert_out "not managed"
}

t_apply_recursive_rejects_dotdot() {
    mkdots "f" "x"
    run apply -r ..
    assert_fails
    run apply -r ../x
    assert_fails
    run apply -r .config/../..
    assert_fails
    run apply -r .
    assert_fails
    assert_no_links
}

# --- argument forms ------------------------------------------------------

t_apply_recursive_trailing_slash() {
    mk_nvim_tree
    run apply -r .config/nvim/
    assert_ok
    assert_link_to "$HOME/.config/nvim/init.lua" "$DOTS/.config/nvim/init.lua"
    assert_dir "$HOME/.config/nvim"
}

t_apply_recursive_absolute_path() {
    mk_nvim_tree
    cd /tmp || exit 2
    run apply -r "$HOME/.config/nvim"
    assert_ok
    assert_link_to "$HOME/.config/nvim/init.lua" "$DOTS/.config/nvim/init.lua"
    assert_dir "$HOME/.config/nvim"
}

t_apply_recursive_mixed_arguments() {
    mkdots ".config/nvim/init.lua" "i"
    mkdots ".bashrc" "b"
    run apply -r .config/nvim .bashrc
    assert_ok
    assert_link_to "$HOME/.config/nvim/init.lua" "$DOTS/.config/nvim/init.lua"
    assert_link_to "$HOME/.bashrc" "$DOTS/.bashrc"
}

t_apply_recursive_names_with_spaces() {
    mkdots ".config/my app/my file.conf" "x"
    mkdots ".config/my app/sub dir/other file" "y"
    run apply -r ".config/my app" -d=0
    assert_ok
    assert_link_to "$HOME/.config/my app/my file.conf" "$DOTS/.config/my app/my file.conf"
    assert_link_to "$HOME/.config/my app/sub dir/other file" "$DOTS/.config/my app/sub dir/other file"
    assert_dir "$HOME/.config/my app/sub dir"
}

t_apply_recursive_name_with_newline() {
    local odd=$'a\nb'
    mkdots ".config/odd/$odd" "x"
    run apply -r .config/odd
    assert_ok
    assert_link_to "$HOME/.config/odd/$odd" "$DOTS/.config/odd/$odd"
}

# --- what must be skipped or linked as a unit ---------------------------

t_apply_recursive_skips_dot_git() {
    mkdots ".config/tool/conf" "c"
    mkdots ".config/tool/.git/HEAD" "ref"
    run apply -r .config/tool
    assert_ok
    assert_link_to "$HOME/.config/tool/conf" "$DOTS/.config/tool/conf"
    assert_missing "$HOME/.config/tool/.git"
}

t_apply_recursive_skips_dot_git_unlimited() {
    mkdots ".config/tool/conf" "c"
    mkdots ".config/tool/sub/.git/HEAD" "ref"
    mkdots ".config/tool/sub/file" "f"
    run apply -r .config/tool -d=0
    assert_ok
    assert_link_to "$HOME/.config/tool/sub/file" "$DOTS/.config/tool/sub/file"
    assert_missing "$HOME/.config/tool/sub/.git"
}

t_apply_recursive_symlinked_dir_as_argument() {
    # a symlink to a directory inside dots must be linked as it is, not expanded
    mkdots "real/x" "x"
    mkdir -p "$DOTS/.config"
    ln -s "$DOTS/real" "$DOTS/.config/theme"
    run apply -r .config/theme
    assert_ok
    assert_link_to "$HOME/.config/theme" "$DOTS/.config/theme"
}

t_apply_recursive_symlinked_dir_inside_directory() {
    mkdots "real/x" "x"
    mkdots ".config/app/a" "a"
    ln -s "$DOTS/real" "$DOTS/.config/theme"
    run apply -r .config -d=0
    assert_ok
    assert_link_to "$HOME/.config/theme" "$DOTS/.config/theme"
    assert_link_to "$HOME/.config/app/a" "$DOTS/.config/app/a"
    assert_dir "$HOME/.config/app"
}

t_apply_recursive_dangling_symlink_in_dots() {
    mkdir -p "$DOTS"
    ln -s /nonexistent/target "$DOTS/dangling"
    run apply -r dangling
    assert_ok
    assert_link_to "$HOME/dangling" "$DOTS/dangling"
}

# --- empty directories ----------------------------------------------------

t_apply_recursive_empty_directory() {
    mkdir -p "$DOTS/.config/nvim"
    run apply .config/nvim -r
    assert_fails
    assert_missing "$HOME/.config/nvim"
    assert_out "Nothing"
}

t_apply_recursive_partial_failure_continues() {
    mkdir -p "$DOTS/empty"
    mkdots "good/f" "g"
    run apply -r empty good
    assert_fails
    assert_out "Nothing to apply"
    assert_link_to "$HOME/good/f" "$DOTS/good/f"
}

t_apply_recursive_empty_subdirectory_ignored() {
    mkdots ".config/nvim/init.lua" "i"
    mkdir -p "$DOTS/.config/nvim/emptydir"
    run apply -r .config/nvim -d=2
    assert_ok
    assert_link_to "$HOME/.config/nvim/init.lua" "$DOTS/.config/nvim/init.lua"
    assert_missing "$HOME/.config/nvim/emptydir"
}

# --- conflicts and backups ------------------------------------------------

t_apply_recursive_existing_file_without_backup() {
    mkdots ".config/nvim/init.lua" "new"
    mkdots ".config/nvim/other.lua" "o"
    mkfile "$HOME/.config/nvim/init.lua" "mine"
    run apply -r .config/nvim
    assert_fails
    assert_regular "$HOME/.config/nvim/init.lua"
    assert_content "$HOME/.config/nvim/init.lua" "mine"
    assert_link_to "$HOME/.config/nvim/other.lua" "$DOTS/.config/nvim/other.lua"
}

t_apply_recursive_with_backup() {
    mkdots ".config/nvim/init.lua" "new"
    mkdots ".config/nvim/other.lua" "o"
    mkfile "$HOME/.config/nvim/init.lua" "mine"
    run apply -r -b .config/nvim
    assert_ok
    assert_link_to "$HOME/.config/nvim/init.lua" "$DOTS/.config/nvim/init.lua"
    assert_link_to "$HOME/.config/nvim/other.lua" "$DOTS/.config/nvim/other.lua"
    local bk
    bk="$(find "$BK" -type f -path '*/.config/nvim/init.lua' | head -n1)"
    if [[ -n "$bk" ]]; then
        assert_content "$bk" "mine"
    else
        fail "backup of init.lua not found"
    fi
}

t_apply_recursive_cutoff_dir_exists_in_home() {
    # depth 1 wants to link "lua" as a unit, but HOME already has a real "lua" directory
    mk_nvim_tree
    mkfile "$HOME/.config/nvim/lua/mine.lua" "mine"
    run apply -r .config/nvim
    assert_fails
    assert_dir "$HOME/.config/nvim/lua"
    assert_content "$HOME/.config/nvim/lua/mine.lua" "mine"
    assert_link_to "$HOME/.config/nvim/init.lua" "$DOTS/.config/nvim/init.lua"
}

t_apply_recursive_cutoff_dir_exists_in_home_with_backup() {
    mk_nvim_tree
    mkfile "$HOME/.config/nvim/lua/mine.lua" "mine"
    run apply -r -b .config/nvim
    assert_ok
    assert_link_to "$HOME/.config/nvim/lua" "$DOTS/.config/nvim/lua"
    local bk
    bk="$(find "$BK" -type f -path '*/.config/nvim/lua/mine.lua' | head -n1)"
    if [[ -n "$bk" ]]; then
        assert_content "$bk" "mine"
    else
        fail "backup of the whole lua directory not found"
    fi
}

# --- running it twice ------------------------------------------------------

t_apply_recursive_twice_is_idempotent() {
    mk_nvim_tree
    run apply -r .config/nvim; assert_ok
    run apply -r .config/nvim
    assert_ok
    assert_out "already applied"
    assert_link_to "$HOME/.config/nvim/init.lua" "$DOTS/.config/nvim/init.lua"
}

t_apply_recursive_directory_already_a_link() {
    # plain "apply dir" first, then "apply -r dir": nothing to do, nothing broken
    mk_nvim_tree
    run apply .config/nvim; assert_ok
    run apply -r .config/nvim
    assert_ok
    assert_out "already applied"
    assert_link_to "$HOME/.config/nvim" "$DOTS/.config/nvim"
    assert_regular "$DOTS/.config/nvim/init.lua"
}

# --- interaction with the other commands ----------------------------------

t_rm_removes_links_made_by_recursive_apply() {
    mk_nvim_tree
    run apply -r .config/nvim; assert_ok
    run rm .config/nvim
    assert_ok
    assert_missing "$HOME/.config/nvim/init.lua"
    assert_missing "$HOME/.config/nvim/lua"
    assert_regular "$DOTS/.config/nvim/init.lua"
}

t_rm_recursive_removes_deep_links_made_by_recursive_apply() {
    mk_nvim_tree
    run apply -r .config/nvim -d=0; assert_ok
    run rm -r .config/nvim
    assert_ok
    assert_missing "$HOME/.config/nvim/init.lua"
    assert_missing "$HOME/.config/nvim/lua/plugins.lua"
    assert_missing "$HOME/.config/nvim/lua/deep/x.lua"
    assert_regular "$DOTS/.config/nvim/lua/deep/x.lua"
}

t_restore_file_linked_by_recursive_apply() {
    mk_nvim_tree
    run apply -r .config/nvim; assert_ok
    run restore .config/nvim/init.lua
    assert_ok
    assert_regular "$HOME/.config/nvim/init.lua"
    assert_content "$HOME/.config/nvim/init.lua" "init"
    assert_missing "$DOTS/.config/nvim/init.lua"
}

# ------------

t_apply_argument_forms() {
    mkdots ".config/nvim/init.lua" "lua"
    local form
    for form in ".config/nvim/" "./.config/nvim" ".config/nvim//" "$HOME/.config/nvim" "$HOME/.config/nvim/"; do
        rm -f "$HOME/.config/nvim"
        run apply "$form"
        assert_ok
        assert_link_to "$HOME/.config/nvim" "$DOTS/.config/nvim"
    done
}

t_apply_independent_of_cwd() {
    mkdots ".config/a" "a"
    mkdots ".config/b" "b"
    cd /tmp || exit 2
    run apply .config/a
    assert_ok
    assert_link_to "$HOME/.config/a" "$DOTS/.config/a"
    cd "$HOME/.config" || exit 2
    run apply .config/b
    assert_ok
    assert_link_to "$HOME/.config/b" "$DOTS/.config/b"
}

t_apply_already_applied() {
    mkdots "f" "x"
    run apply f; assert_ok
    run apply f
    assert_ok
    assert_out "already applied"
}

t_apply_existing_without_backup_is_refused() {
    mkdots ".bashrc" "theirs"
    mkfile "$HOME/.bashrc" "mine"
    run apply .bashrc
    assert_fails
    assert_regular "$HOME/.bashrc"
    assert_content "$HOME/.bashrc" "mine"
}

t_apply_with_backup() {
    mkdots ".bashrc" "theirs"
    mkdots ".zshrc" "theirs-z"
    mkfile "$HOME/.bashrc" "mine"
    mkfile "$HOME/.zshrc" "mine-z"
    run apply -b .bashrc
    assert_ok
    assert_link_to "$HOME/.bashrc" "$DOTS/.bashrc"
    local bk
    bk="$(find "$BK" -type f -name .bashrc | head -n1)"
    assert_content "$bk" "mine"

    run apply .zshrc --backup        # option after the file, long form
    assert_ok
    assert_link_to "$HOME/.zshrc" "$DOTS/.zshrc"
}

t_apply_backup_keeps_nested_path() {
    mkdots ".config/x/y" "theirs"
    mkfile "$HOME/.config/x/y" "mine"
    run apply -b .config/x/y
    assert_ok
    local bk
    bk="$(find "$BK" -type f -path '*/.config/x/y' | head -n1)"
    assert_content "$bk" "mine"
}

t_apply_backup_two_files_only_first_exists() {
    mkfile "$HOME/a" "mine-a"
    mkdots "a" "dots-a"
    mkdots "b" "dots-b"
    run apply -b a b
    assert_ok
    assert_link_to "$HOME/a" "$DOTS/a"
    assert_link_to "$HOME/b" "$DOTS/b"
    [[ "$(count_dirs "$BK")" -eq 1 ]] || fail "expected exactly one backup directory"
}

t_apply_backup_of_dangling_symlink() {
    mkdots "f" "x"
    ln -s /nonexistent/target "$HOME/f"
    run apply -b f
    assert_ok
    assert_link_to "$HOME/f" "$DOTS/f"
}

t_apply_backup_rotation_keeps_ten() {
    local i name
    for i in $(seq 1 10); do
        name="$(printf '2020-01-01-0000%02d' "$i")"
        mkdir -p "$BK/$name"
        touch -d "@$((1600000000 + i))" "$BK/$name"
    done
    mkfile "$HOME/f" "old"
    mkdots "f" "new"
    run apply -b f
    assert_ok
    [[ "$(count_dirs "$BK")" -eq 10 ]] || fail "expected 10 backups, got $(count_dirs "$BK")"
    assert_missing "$BK/2020-01-01-000001"      # the oldest one is gone
    [[ -d "$BK/2020-01-01-000010" ]] || fail "newest old backup should be kept"
}

t_apply_rejects_empty_dot_dotdot() {
    mkdots "f" "x"
    run apply "";   assert_fails
    run apply ".";  assert_fails
    run apply "..";  assert_fails
    assert_missing "$TEST_ROOT/f"
}

t_apply_dotdot_cannot_escape_home() {
    # Needs the ".." check. Fails until that check is added.
    mkdir -p "$DOTS/../escape"
    run apply ../escape
    assert_fails
    assert_missing "$TEST_ROOT/escape"
}

t_apply_no_files_and_bad_option() {
    run apply;           assert_fails
    run apply -b;        assert_fails
    mkdots "f" "x"
    run apply -x f;      assert_fails
    assert_missing "$HOME/f"
}

t_apply_not_managed() {
    run apply nothing-here
    assert_fails
    assert_out "not managed"
}

t_apply_inside_applied_directory_does_not_clobber() {
    mkdots ".config/nvim/init.lua" "lua"
    run apply .config/nvim; assert_ok
    run apply -b .config/nvim/init.lua
    assert_fails
    assert_regular "$DOTS/.config/nvim/init.lua"
    assert_content "$DOTS/.config/nvim/init.lua" "lua"
}

#####
# rm
#####

t_rm_single_link() {
    mkfile "$HOME/f" "x"
    run adopt f
    run rm f
    assert_ok
    assert_missing "$HOME/f"
    assert_regular "$DOTS/f"            # managed copy is untouched
}

t_rm_directory_non_recursive_vs_recursive() {
    mkdots ".config/a" "a"
    mkdots ".config/sub/b" "b"
    run apply .config/a .config/sub/b; assert_ok

    run rm .config
    assert_ok
    assert_missing "$HOME/.config/a"
    assert_link_to "$HOME/.config/sub/b" "$DOTS/.config/sub/b"

    run rm -r .config
    assert_ok
    assert_missing "$HOME/.config/sub/b"
    assert_regular "$DOTS/.config/sub/b"
}

t_rm_refuses_foreign_link() {
    mkfile "$TEST_ROOT/other" "o"
    ln -s "$TEST_ROOT/other" "$HOME/foreign"
    run rm foreign
    assert_fails
    assert_link_to "$HOME/foreign" "$TEST_ROOT/other"
}

t_rm_refuses_regular_file_and_outside() {
    mkfile "$HOME/plain" "p"
    run rm plain
    assert_fails
    assert_regular "$HOME/plain"
    run rm /etc
    assert_fails
}

t_rm_directory_without_links() {
    mkdir -p "$HOME/empty"
    run rm empty
    assert_fails
}

t_rm_no_files_and_bad_option() {
    run rm;        assert_fails
    run rm -r;     assert_fails
    run rm -x f;   assert_fails
}

#####
# rm -p / --prune   (paste this block before the "Runner" section)
#####

t_rm_prune_removes_links_and_leftover_directories() {
    mk_applied_nvim_tree
    run rm -r -p .config/nvim
    assert_ok
    assert_missing "$HOME/.config/nvim"
    assert_dir "$HOME/.config"                       # the parent of the argument stays
    assert_regular "$DOTS/.config/nvim/init.lua"     # managed files are untouched
    assert_regular "$DOTS/.config/nvim/lua/deep/x.lua"
}

t_rm_prune_deep_chain_with_a_single_link() {
    # only the deepest directory holds a link; every level above it must still go
    mkdots ".config/nvim/a/b/c/f" "f"
    run apply .config/nvim -d=0; assert_ok
    run rm -r -p .config/nvim
    assert_ok
    assert_missing "$HOME/.config/nvim/a/b/c"
    assert_missing "$HOME/.config/nvim/a/b"
    assert_missing "$HOME/.config/nvim/a"
    assert_missing "$HOME/.config/nvim"
    assert_dir "$HOME/.config"
}

t_rm_prune_result_does_not_depend_on_removal_order() {
    # many links on different levels, so the order in which find lists them varies
    local i
    for i in 1 2 3 4 5 6; do
        mkdots ".config/app/l$i/f$i" "$i"
        mkdots ".config/app/l$i/m$i/g$i" "$i"
        mkdots ".config/app/top$i" "$i"
    done
    run apply .config/app -d=0; assert_ok
    run rm -r -p .config/app
    assert_ok
    assert_missing "$HOME/.config/app"
    assert_dir "$HOME/.config"
}

t_rm_prune_summary_counts_directories() {
    mk_applied_nvim_tree
    run rm -r -p .config/nvim
    assert_ok
    assert_out "Links removed: 3"
    assert_out "Directories pruned: 3"
}

# --- what must be kept -----------------------------------------------------

t_rm_prune_keeps_directories_with_user_files() {
    mk_applied_nvim_tree
    mkfile "$HOME/.config/nvim/lua/mine.txt" "mine"
    run rm -r -p .config/nvim
    assert_ok                                         # a directory that stays is not an error
    assert_missing "$HOME/.config/nvim/init.lua"
    assert_missing "$HOME/.config/nvim/lua/plugins.lua"
    assert_missing "$HOME/.config/nvim/lua/deep"      # held only links: pruned
    assert_regular "$HOME/.config/nvim/lua/mine.txt"
    assert_content "$HOME/.config/nvim/lua/mine.txt" "mine"
    assert_dir "$HOME/.config/nvim/lua"               # holds the user's file: stays
    assert_dir "$HOME/.config/nvim"                   # holds lua: stays
    assert_out "Directories pruned: 1"
}

t_rm_prune_keeps_directories_with_foreign_symlinks() {
    mk_applied_nvim_tree
    mkfile "$TEST_ROOT/other" "o"
    ln -s "$TEST_ROOT/other" "$HOME/.config/nvim/lua/foreign"
    run rm -r -p .config/nvim
    assert_ok
    assert_link_to "$HOME/.config/nvim/lua/foreign" "$TEST_ROOT/other"
    assert_dir "$HOME/.config/nvim/lua"
    assert_dir "$HOME/.config/nvim"
    assert_missing "$HOME/.config/nvim/lua/deep"
}

t_rm_prune_leaves_preexisting_empty_directories() {
    # an empty directory the user made on purpose is not ours to delete
    mk_applied_nvim_tree
    mkdir -p "$HOME/.config/nvim/swap"
    mkdir -p "$HOME/.config/nvim/cache/inner"
    run rm -r -p .config/nvim
    assert_ok
    assert_dir "$HOME/.config/nvim/swap"
    assert_dir "$HOME/.config/nvim/cache/inner"
    assert_dir "$HOME/.config/nvim"
    assert_missing "$HOME/.config/nvim/lua"           # ours: held only links
}

t_rm_prune_mismatched_link_is_not_removed_and_keeps_directory() {
    # a link into dotfiles, but not to its own counterpart: refused, so its directory stays
    mk_applied_nvim_tree
    mkdots "elsewhere" "e"
    ln -s "$DOTS/elsewhere" "$HOME/.config/nvim/lua/odd"
    run rm -r -p .config/nvim
    assert_fails
    assert_link_to "$HOME/.config/nvim/lua/odd" "$DOTS/elsewhere"
    assert_dir "$HOME/.config/nvim/lua"
    assert_dir "$HOME/.config/nvim"
}

t_rm_prune_directory_without_links_is_left_alone() {
    mkdir -p "$HOME/empty"
    run rm -p empty
    assert_fails
    assert_dir "$HOME/empty"
}

t_rm_prune_unrelated_directories_are_untouched() {
    mk_applied_nvim_tree
    mkdir -p "$HOME/.config/other/empty"
    mkfile "$HOME/.config/keep/file" "k"
    run rm -r -p .config/nvim
    assert_ok
    assert_dir "$HOME/.config/other/empty"
    assert_regular "$HOME/.config/keep/file"
}

# --- boundary --------------------------------------------------------------

t_rm_prune_never_removes_the_parent_of_the_argument() {
    mkdots ".config/app/sub/f" "f"
    run apply .config -d=0; assert_ok
    run rm -r -p .config/app
    assert_ok
    assert_missing "$HOME/.config/app"
    assert_dir "$HOME/.config"                        # now empty, still there
    assert_dir "$HOME"
}

t_rm_prune_works_on_the_argument_directory_itself() {
    # links directly inside the argument: the argument directory goes when it is left empty
    mkdots ".config/nvim/init.lua" "i"
    mkdots ".config/nvim/other.lua" "o"
    run apply -r .config/nvim; assert_ok
    run rm -p .config/nvim
    assert_ok
    assert_missing "$HOME/.config/nvim"
    assert_dir "$HOME/.config"
}

# --- recursion interplay ---------------------------------------------------

t_rm_prune_without_recursive_only_touches_the_top_level() {
    mk_applied_nvim_tree
    run rm -p .config/nvim
    assert_ok
    assert_missing "$HOME/.config/nvim/init.lua"                          # direct link: removed
    assert_link_to "$HOME/.config/nvim/lua/plugins.lua" "$DOTS/.config/nvim/lua/plugins.lua"
    assert_dir "$HOME/.config/nvim/lua/deep"
    assert_dir "$HOME/.config/nvim"                   # still holds lua
}

t_rm_prune_without_recursive_removes_emptied_directory() {
    mkdots ".config/nvim/init.lua" "i"
    mkdots ".config/nvim/lua/p.lua" "p"
    run apply .config/nvim -r; assert_ok              # depth 1: init.lua and the lua directory are links
    run rm -p .config/nvim
    assert_ok
    assert_missing "$HOME/.config/nvim"
    assert_regular "$DOTS/.config/nvim/lua/p.lua"
}

# --- symlink arguments: prune does nothing -----------------------------------

t_rm_prune_ignored_for_directory_link_argument() {
    mkdots ".config/nvim/init.lua" "i"
    run apply .config/nvim; assert_ok                 # ~/.config/nvim is itself a link
    run rm -p .config/nvim
    assert_ok
    assert_missing "$HOME/.config/nvim"
    assert_dir "$HOME/.config"                        # empty now, but not ours to prune
}

t_rm_prune_ignored_for_directory_link_in_home() {
    mkdots "bin/tool" "t"
    run apply bin; assert_ok
    run rm -p bin
    assert_ok
    assert_missing "$HOME/bin"
    assert_dir "$HOME"
}

t_rm_prune_ignored_for_file_link_argument() {
    mkdots ".config/nvim/init.lua" "i"
    run apply .config/nvim/init.lua; assert_ok
    run rm -p .config/nvim/init.lua
    assert_ok
    assert_missing "$HOME/.config/nvim/init.lua"
    assert_dir "$HOME/.config/nvim"                   # empty now, but not pruned for a file argument
}

# --- without the option ----------------------------------------------------

t_rm_without_prune_keeps_empty_directories_and_says_nothing() {
    mk_applied_nvim_tree
    run rm -r .config/nvim
    assert_ok
    assert_missing "$HOME/.config/nvim/init.lua"
    assert_dir "$HOME/.config/nvim/lua/deep"
    assert_dir "$HOME/.config/nvim/lua"
    assert_not_out "pruned"
}

# --- argument forms --------------------------------------------------------

t_rm_prune_long_options() {
    mk_applied_nvim_tree
    run rm --recursive --prune .config/nvim
    assert_ok
    assert_missing "$HOME/.config/nvim"
}

t_rm_prune_option_order() {
    mk_applied_nvim_tree
    run rm .config/nvim -p -r
    assert_ok
    assert_missing "$HOME/.config/nvim"
}

t_rm_prune_absolute_path_and_trailing_slash() {
    mk_applied_nvim_tree
    cd /tmp || exit 2
    run rm -r -p "$HOME/.config/nvim/"
    assert_ok
    assert_missing "$HOME/.config/nvim"
}

t_rm_prune_multiple_arguments() {
    mkdots ".config/a/sub/f" "a"
    mkdots ".config/b/sub/f" "b"
    run apply .config/a .config/b -d=0; assert_ok
    run rm -r -p .config/a .config/b
    assert_ok
    assert_missing "$HOME/.config/a"
    assert_missing "$HOME/.config/b"
    assert_dir "$HOME/.config"
}

t_rm_prune_names_with_spaces() {
    mkdots ".config/my app/sub dir/my file" "x"
    run apply ".config/my app" -d=0; assert_ok
    run rm -r -p ".config/my app"
    assert_ok
    assert_missing "$HOME/.config/my app"
    assert_dir "$HOME/.config"
}

# --- links that cannot be classified as normal -------------------------------

t_rm_prune_handles_dangling_links() {
    mkdots ".config/nvim/lua/init.lua" "i"
    run apply .config/nvim -d=0; assert_ok
    rm -f "$DOTS/.config/nvim/lua/init.lua"           # the managed file disappears: the link dangles
    run rm -r -p .config/nvim
    assert_ok
    assert_missing "$HOME/.config/nvim"
}

t_rm_prune_unsupported_option_still_rejected() {
    mk_applied_nvim_tree
    run rm -r -x .config/nvim
    assert_fails
    assert_link_to "$HOME/.config/nvim/init.lua" "$DOTS/.config/nvim/init.lua"
}

#####
# clone / pull / push
#####

t_clone_fresh() {
    make_remote
    run clone "$REMOTE"
    assert_ok
    assert_content "$DOTS/.bashrc" "from-remote"
}

t_clone_into_existing_empty_dir() {
    make_remote
    mkdir -p "$DOTS"
    run clone "$REMOTE"
    assert_ok
    assert_content "$DOTS/.bashrc" "from-remote"
}

t_clone_same_url_twice() {
    make_remote
    run clone "$REMOTE"; assert_ok
    run clone "$REMOTE"
    assert_fails
    assert_out "already cloned"
}

t_clone_different_url_into_existing_repo() {
    make_remote
    git init -q --bare "$TEST_ROOT/other.git"
    run clone "$REMOTE"; assert_ok
    run clone "$TEST_ROOT/other.git"
    assert_fails
    assert_out "doesn't have remote"
}

t_clone_into_non_empty_dir() {
    make_remote
    mkdots "something" "x"
    run clone "$REMOTE"
    assert_fails
    assert_out "not empty"
    assert_content "$DOTS/something" "x"
}

t_clone_bad_arguments() {
    make_remote
    run clone;                    assert_fails
    run clone "$REMOTE" extra;    assert_fails
    run clone "$TEST_ROOT/nope";  assert_fails
}

t_clone_when_home_is_a_git_repo() {
    # An empty dots dir inside a repo-tracked HOME must not count as "a git repo"
    make_remote
    git init -q -b main "$HOME"
    mkdir -p "$DOTS"
    run clone "$REMOTE"
    assert_ok
    assert_content "$DOTS/.bashrc" "from-remote"
}

t_pull_gets_new_commits() {
    make_remote
    run clone "$REMOTE"; assert_ok
    mkfile "$SEED/new-file" "new"
    git -C "$SEED" add -A
    git -C "$SEED" commit -q -m second
    git -C "$SEED" push -q origin main
    run pull
    assert_ok
    assert_content "$DOTS/new-file" "new"
}

t_push_sends_commits() {
    make_remote
    run clone "$REMOTE"; assert_ok
    mkfile "$DOTS/local-file" "local"
    git -C "$DOTS" add -A
    git -C "$DOTS" commit -q -m local
    run push
    assert_ok
    local n
    n="$(git -C "$REMOTE" log --oneline main | wc -l)"
    (( n == 2 )) || fail "remote should have 2 commits, has $n"
}

t_pull_push_without_repo() {
    run pull; assert_fails
    run push; assert_fails
    mkdir -p "$DOTS"
    run pull
    assert_fails
    assert_out "Not a Git repository"
    run push
    assert_fails
    assert_out "Not a Git repository"
}

t_pull_push_reject_arguments() {
    make_remote
    run clone "$REMOTE"; assert_ok
    run pull extra; assert_fails
    run push extra; assert_fails
}

t_pull_when_home_is_a_git_repo_and_dots_empty() {
    git init -q -b main "$HOME"
    mkdir -p "$DOTS"
    run pull
    assert_fails
    assert_out "Not a Git repository"
}

#####
# Runner
#####

passed=0
failed=0
failed_list=()

for fn in $(compgen -A function t_); do
    if [[ -n "$FILTER" && "$fn" != *"$FILTER"* ]]; then
        continue
    fi
    out="$( ( FAILS=0; new_env; "$fn"; (( FAILS == 0 )) ) 2>&1 )"
    rc=$?
    if [[ $rc -eq 0 ]]; then
        printf 'PASS  %s\n' "$fn"
        passed=$((passed + 1))
    else
        printf 'FAIL  %s\n' "$fn"
        [[ -n "$out" ]] && printf '%s\n' "$out"
        failed=$((failed + 1))
        failed_list+=("$fn")
    fi
done

echo
echo "Passed: $passed   Failed: $failed"
if (( failed > 0 )); then
    printf '  - %s\n' "${failed_list[@]}"
    exit 1
fi
exit 0
