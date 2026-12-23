# Neovim in Rex

Use Neovim 0.13 or newer. On first launch, `vim.pack` installs the two plugins
pinned in `nvim-pack-lock.json`. Neovim uses the terminal palette, so changing
the theme in Rex updates open editors too. The current line number uses Rex's
text color in bold. Gray numbers show the distance to other lines.

Press `Esc` for Normal mode. Type keys in sequence unless joined by `+`.

## Files and buffers

| Keys | Action |
| --- | --- |
| `Space f` | Edit the path and fuzzy-find a file or directory |
| `Space b` | Fuzzy-find an open buffer |
| `Ctrl+n` / `Ctrl+p` | Next / previous picker result |
| `Tab` | Complete the selected path in the file picker or preview a buffer in the buffer picker |
| `Enter` / `Esc` | Open the selection / cancel |
| `]b` / `[b` | Next / previous buffer |
| `Ctrl+6` | Switch back to the alternate file |
| `:bd` | Close the current buffer |

`Space f` starts in the current file's directory or the folder shown in Oil.
Type a few letters to fuzzy-match names in that folder, including dotfiles.
Press `Tab` on a directory to search inside it or `Ctrl+w` to go up one level.
`Backspace` removes one path component at a time. For example, `~/Dev/My App/src`
becomes `~/Dev/My App/`, then `~/Dev/`.
Use the left and right arrows to edit the path, or `Ctrl+u` to clear it and
type a new path such as `~/Dev/`. Relative paths start at `:pwd`.

Press `Enter` on a file to edit it or on a directory to open it in Oil.
With the initial `./` selected, `Enter` opens the displayed directory.

## Edit a directory with Oil

Start with `nvim .`, or press `Space e` or `-` from a file. Like `ls -1`, Oil
lists files and directories together by name, one editable entry per line.
Directories appear in blue with a trailing `/`.

| Keys | Action |
| --- | --- |
| `j` / `k` | Move down / up |
| `Enter` / `-` | Open entry / go up one directory |
| `/text` then `Enter`, `n` / `N` | Search names, then jump forward / back |
| `g.` | Toggle hidden files |
| `cw` / `A` | Change a word in a name / append to it |
| `o` | Add a filename on a new line. End it with `/` for a directory |
| `dd` | Queue an entry for Trash |
| `u` | Undo a pending edit |
| `:w` then `y` / `n` | Review changes and confirm / cancel the write |
| `Ctrl+c` / `g?` | Close Oil / show Oil shortcuts |

## Markdown

Long paragraphs wrap at word boundaries without adding line breaks to the file.
Wrapped list items line up under their first word.

| Keys | Action |
| --- | --- |
| `j` / `k` | Move down / up one screen row, including in Visual mode |
| `5j` / `5k` | Move five file lines using the relative numbers |
| `gqap` | Reformat the current paragraph with real line breaks |
| `gO` | Open the heading outline |
| `]]` / `[[` | Jump to the next / previous heading |

## Native multicursors

| Keys | Action |
| --- | --- |
| `Q` | Toggle an extra cursor here, then move to the next spot |
| `V` then `j` or `k`, then `Q` | Place one cursor per selected line |
| `zq*` | Place cursors on all occurrences of the word under the cursor |
| `zqgn` | Place cursors on all matches of the last search |
| `]C` / `[C` | Jump to the next / previous cursor |
| `Ctrl+l` / `gQ` | Clear / restore cursors |

**Rename a word everywhere in a buffer.** Put the cursor on the word, type
`zq*gvc`, enter the replacement, then press `Esc` and `Ctrl+l`.

**Add a prefix to three filenames.** In Oil, move to the first character
of the first name and type `VjjQi`. Use lowercase `i` because uppercase `I`
can insert text before Oil's hidden file IDs. Type the prefix, press `Esc`
and `Ctrl+l`, then run `:w`. Check that the preview shows three moves
before pressing `y`.

## Everyday editing

`h j k l` move left, down, up and right. `w` and `b` move by word. `0` and `$`
jump to line ends. `gg` and `G` jump to the first and last lines.
`i` inserts, `Esc` returns to Normal mode, `u` undoes, and `Ctrl+r` redoes.
Use `:w` to save and `:q` to quit.

Mist stays off at startup. Run `:packadd mist` before opening notes to enable
it for this session, then use `:MistAgenda` or `:MistToday`.
