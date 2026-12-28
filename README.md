# TildLin

Manage dotfiles—or any files under `$HOME`—by moving them into a mirror directory and replacing them with symlinks.

> **Disclaimer:** This is a Bash learning project. Expect rough edges, breaking changes, or eventual abandonment.

## About

**TildLin** comes from **tilde** (`~`, representing `$HOME`) and **link** (the symlinks it manages). It only operates on paths inside your home directory.

## How It Works

`tildlin` mirrors the relative structure of files from `$HOME` inside a **managed directory** (currently hardcoded for simplicity), then links them back:

```text
~/.config/nvim/init.lua  ──▶  <managed_dir>/.config/nvim/init.lua
~/.backups/<timestamp>/  ──▶  optional backups created by `apply -b`
```

Before:

```text
~/.bashrc
~/.config/kitty/kitty.conf
```

After:

```text
~/.bashrc
    -> ~/.local/share/tildlin/dotfiles/.bashrc

~/.config/kitty/kitty.conf
    -> ~/.local/share/tildlin/dotfiles/.config/kitty/kitty.conf
```

### Storage locations

TildLin uses the following fixed locations:

| Purpose | Location |
|---|---|
| Managed files | ~/.local/share/tildlin/dotfiles |
| Backups | ~/.local/share/tildlin/dotfiles_backup |

The storage and backup locations are currently hardcoded. Custom storage paths are not supported.

## Features

Core features:
- Move files and directories into managed storage
- Create symbolic links at their corresponding locations in HOME
- Restore managed objects to their original locations
- Safely remove symbolic links pointing to their expected managed objects
- Clone a Git repository directly into managed storage
- Pull and push changes through Git

 **NOTE:** git interaction is intentionally limited. For advanced Git operations use Git directly inside the managed directory.

## Commands

| name | description |
| --- |--- |
| [`adopt`](#adopt-file-or-directory-to-manage-it) | Move HOME objects into managed storage and replace them with symlinks |
| [`restore`](#restore-symlink-back-to-original) | Restore managed objects to their original HOME locations |
| [`apply`](#apply-managed-files-on-another-machine) | Create HOME symlinks for managed objects |
| [`remove`, `rm`](#remove-managed-synlinks) | Remove matching managed symlinks without deleting their targets |
| [`clone`](#clone-repository) | Clone a repository into managed storage |
| [`pull`](#pull-update) | Fetch remotes and pull fast-forward changes |
| [`push`](#push-changes-to-remote-with-auto-add-and-commit) | Push committed repository changes |
| [`git`](#git-integration-for-convenience) | Use all git functionality directly inside managed storage |
| `help` |  Display general or command-specific usage |

For more information about each command look in [usage](#usage) section.

## Usage

### Adopt file or directory to manage it

```bash
tildlin adopt <path>...
```

`adopt` preserves the object's path relative to $HOME, moves the original into the managed directory, and replaces it with a symbolic link.

You can point to any amount of files or directories to be adopted.
Accepted only those that located inside your `~` (`$HOME`) directory.
It will not overwrite existing managed destinations.
Existing symbolic links are moved without resolving their targets.

#### Examples

```bash
tildlin adopt ~/.bashrc
tildlin adopt ~/.config/kitty
tildlin adopt ~/.config/nvim/*.lua
tildlin adopt ~/.bashrc ~/.vimrc ~/.config/kitty
```

### Restore symlink back to original

```bash
tildlin restore <path>...
```

Use `restore` when you want to stop managing an object while keeping it at its original location.

```bash
tildlin restore ~/path/to/file
```

It will look if pointed link leads to expected target inside managed directory and move that target on place where link was. Link will be automatically removed.

If the managed target does not exist, TildLin reports an error and leaves the symbolic link untouched.

#### Examples

```bash
tildlin restore ~/.bashrc
tildlin restore ~/.config/kitty
tildlin restore ~/.bashrc ~/.vimrc
```

### Apply managed files on another machine

```bash
tildlin apply [options] <path>...
```

`apply` creates symbolic links in `$HOME` for objects **already stored** in the managed directory.

While `adopt` moves existing objects into managed storage, `apply` makes already-managed objects available at their corresponding locations in `$HOME`.

It supports creation of symbolic links per object or all object inside directory recursively.
Depth, how deep recursion can be extended beyond prompted directory, but also its sub-directories.

If there already file exist, by default `tildlin` will not touch it and notify about.
But there option `-b` or `--backup` to automatially create backup of that file.
All backups are stored inside separate directory and sorted by time it was created.

#### Options

| Option | Suggested description |
| `-b`, `--backup`  |  Back up conflicting HOME objects before replacing them with symbolic links |
| `-r`, -`-recursive` | Apply directory contents recursively using the default depth of 1 |
| `-d=N`, `--depth=N` | Set recursion depth; 0 means unlimited |

#### Examples

Create one symbolic link for the entire directory
Command:
```bash
tildlin apply .config/nvim
```
Result:
```text
~/.config/nvim
    -> managed/.config/nvim
```

Create individual links for immediate content of the directory
Command:
```bash
tildlin apply -r .config/nvim
```
Result:
```text
~/.config/nvim/init.lua
    -> managed/.config/nvim/init.lua

~/.config/nvim/lua
    -> managed/.config/nvim/lua
```

Expand **two** levels before linking directories as whole objects
```bash
tildlin apply --depth=2 .config/nvim
```

Recursively link all non-directory objects **on all depths**
```bash
tildlin apply --depth=0 .config/nvim
```

Perform automatic backup
```bash
tildlin apply -b .config/nvim
```

### Remove managed synlinks

```bash
tildlin rm [options] <path>...
```

```bash
tildlin remove [options] <path>...
```

To safely remove managed symbolic link use command `rm` or `remove`. It will not remove nothing else except symbolic links pointing to their corresponding location inside managed directory.

#### Options

| Option | Description|
| --- | ---|
| `-r`, `--recursive` | Search sub directories for managed symbolic links |
| `-p`, `--prune` | Remove empty parent directories within the specified directory |

#### Examples

Remove symbolic link
```bash
tildlin rm ~/.bashrc
tildlin remove ~/.bashrc
```

Search only inside immediate directory
```bash
tildlin rm ~/.config
```

Search recursively
```bash
tildlin rm -r ~/.config
```

Remove matching links and attempt to prune empty directories after them within the specified directory.



### Clone repository

```bash
clone <git-repo-url>
```

`clone` clones git repository to the managed location directly.

```bash
tildlin clone <URL>
```

No extra git arguments accepted. It only clones git repository to the managed directory.

#### Workflow example

`clone` and `apply` after it.

```bash
tildlin clone <repository-url>
tildlin apply .config/nvim
```

### Pull update

```bash
tildlin pull
```

`pull` fetches all remotes and then performs a fast-forward-only pull. New files are not automatically applied to `$HOME`.

```bash
tildlin pull
```

Also no arguments accepted. If fast forward not available, you'll get notified with usual git error.

#### Workflow example

Do update existing files and download new, perform `pull`. It there **new files**, perform `apply` to ally then. Already applied ones will be updated automatically if `--fast-forward` is possible. If not you will need to resolve it manually.

```bash
tildlin pull
tildlin apply .config/new-app
```

### Push changes to remote with auto add and commit

```bash
tildlin push
```

```bash
tildlin push <commit message>
```

`push` command will automatically add, commit and push changes.
Accept commit message as optional argument. It not used, auto-commit with timestamp will be used.


#### Examples

```bash
tilding push
```

```bash
tildlin push "updated nvim config"
```

### Git integration for convenience

```
tildlin git <command> [args...]
```

Runs a Git command in the managed directory directory from wherever you are, so you don't need to `cd` into it. It's meant for users who know Git and need more control than `pull` and `push` offer.

```bash
# See what has changed
tildlin git status
tildlin git diff

# Commit only one file, then publish it
tildlin git add .bashrc
tildlin git commit -m "Update bash aliases"
tildlin git push

# Browse history
tildlin git log --oneline -n 10

# Discard uncommitted, unstaged changes to a file
tildlin git restore .bashrc
```

**Notes**

- File paths are relative to the managed directory, not your current one.
- Git options placed before the command (`-C`, `-c`, `--git-dir`, etc.) are not accepted.
- This is a convenience command, not a sandbox. Some Git commands can read or write outside the managed directory.
