# TildLin

Manage dotfiles, or actually any files inside $HOME directory by mowing them.


It's just my BASH learning project, so can have some issues and may be updated to sumpoint or be forbeedn. Be aware.

## What is   `tildlin`

`tildlin` maid from two words:

Tilde, as sumbol pointinh to users `home` directory.
Link, which is tied how this script works.

## How it works

As name sujests, it works only inside users `$HOME`.

`tildlin` stores all files inside separate directory, whisch is mirrors `home` by structure.
And creates symbolic lincs to soesponding locations inside users `home`.

All moved original are stored inside separate `managed directory`, which location curretly hardcoded to keep things simple.

## Waht it can

In its basis, it can only:
- move files to managed directory
- palace symlinks where original was or supposed to be
- repklaece symlink back to original
- remove only symlinks which poins to coresponding location internaly
- clone git repositories
- pull changes from git repository

It can `adopt` original files or directories as input, move it to its management directory mirorring exact relative location to `$HOME` there and placa sumlink where original was pointing to the new location.

It also possible to `restore` symlink back to original, in that case original will be mowed from managed directory.

If mangent directory have file or directory that yet not exist inside home, user can just `apply` that object and link will automatially plased to exact source they pointed. If source do not exist, script wil throw an error and not place dangling symlink.

Even possible to `remove` symlink without moving original to the home. Usewfull if you want just get rid of that config file on machine but not to move out fron the repo.

Weary basic git functionality. Only `clone`, `pull` and `push` are available, without arguments to keep things simple.

## Usage

### Adopt file or directory to manage

```bash
tildlin adopt ~/path/to/file
```

You can point to any amount of files or directories to be adopted.
Accepted only those that located inside your `~` (`$HOME`) directory.

### Restore symlink back to original

If you `adopt`ed some file, and than desided you dot to manage it anymoreb ut have original in place, you can restore it.

```bash
tildlin restore ~/path/to/file
```

It will look if pointed link leads to expected target inside managed directory and move that target on plave where link was. Link will be automatically removed.

If target dont exist, you will only get error mesage saing it.

### Apply managed files on another machine

When you want to get those already stored files and moved inside amanaged directory to the new machie.

```bash
tildlin apply path/to/file
```

It will find that file (or directory) inside managed directory and place symlink inside corecponding location in `$HOME` pointing to it.

If there already file exist, by default `tildlin` will not touch it and notify about.

But there option `-b` or `--backup` to automatially create backup of that file.

All backups are stored inside separate directory and sorted by time it was created.

### Reove managed synlinks

If you want to remove managed symlinks, but be sure only ones managed with `tildlin`, you can use argument `rm`. It will not remove nothing else exept symlinks pointing to their coresponding location inside managed directory.

```bash
tildlin rm ~/path/to/file
```

### Clone repository

```bash
tildlin clone <URL>
```

No extra git arguments accepted. It only clones git repository to the managed directory.

### Pull

```bash
tildlin pull
```

Also no arguments accepted. If fast forward not available, you'll get notified with usual git error.

### Push

```bash
tilding push
```

Same as with `pull`. 

## Parameters

| name | description | options |
| --- |--- | ---|
| `adopt` | Take as input original file at original location, amoves to management directory replication relative path to `$HOME` and puts symlink on place of the original |    |
| `restore` | Restores original files on place of the symlinks pointing to corecponding location |   |
| `apply` | Places symlinks  at coresponding locations pointing to the manged files taken as input | `-b` `--backup` - if inside `$HOME` directory target already exist, it wll create backup of it instead of skipping |
| `rm` | Removes only symlinks at `$HOME` pointind to coresponding file inside managed directory. If target is a directory, will remove links inside it |   |
| `clone` | Clones git repository. Can only take one URL without any arguments. Automatically clones inside managed directory. |   |
| `pull` | Performs `git pull --ff-only` in managed directory. No arguments are accepted. |   |
| `push` | Performs `git push` for managed directory. No arguments are accepted. require to git repository and remote to be setup |    |
| `remote` | Setups git remote URL. |    |
