# LUnix NG for the Commander X16

LUnix NG (LNG, "Little Unix, next generation") is a small Unix-like operating
system written in 6502 assembly language. It was made by Daniel Dallmann and
others for the Commodore 64 and 128. This repository is a port of LNG 0.22 to
the [Commander X16](https://www.commanderx16.com), developed and tested with
the emulator. It hasn't been tried on real hardware yet.

What it offers:

- preemptive multitasking with up to 32 processes, pipes and signals
- six consoles with 80x60 characters, colors and beep
- files and directories on the SD card or, in the emulator, in a folder of
  your computer
- a shell with command line editing, history, TAB completion, wildcards,
  redirection and scripts
- `vi`, a full screen editor for files of up to about 55 KB
- a RAM bank of its own (8 KB) for every process
- about 55 commands, and a help page for nearly all of them

LNG is loaded as a normal program and uses the KERNAL of the X16 for the
keyboard and the disc. The ROM isn't changed.

## Quick start

You need a Unix-like system with `make` and a C compiler, and the
[X16 emulator](https://github.com/X16Community/x16-emulator) with its ROM.

```
git clone https://github.com/dleecurt/x16-lng
cd x16-lng
make package
x16emu -rtc -fsroot pkg/x16disc
```

LNG starts automatically and shows the prompt of the shell, `#`. Try these:

```
help             list of all help pages
help sh          help page of the shell
ls -l            list files
vi notes         write something (i to type, ESC, then :wq to save)
cat notes ! wc   count lines, words and characters
ls ! grep my     only the names that contain "my"
ps               running processes
```

The pipe symbol is `!`, not `|`.

`make package` creates two things:

| File | Contents |
|---|---|
| `pkg/x16disc/` | everything that belongs on the disc |
| `pkg/lunix-x16.prg` | the system itself, same as `x16disc/AUTOBOOT.X16` |

`pkg/x16disc` is created from scratch every time, so **don't keep your own
files there**. Copy it to another folder and start the emulator with that one.

**SD card:** copy the contents of `pkg/x16disc`, including the hidden file
`.lunixrc`, to the root directory of the card (or card image, option `-sdcard`).

**Older ROMs** that don't know `AUTOBOOT.X16`:
`x16emu -rtc -fsroot pkg/x16disc -prg pkg/lunix-x16.prg -run`

## Using it

### Keys

| Key | |
|---|---|
| F1 - F6 | go to console 1 - 6 |
| F7, F8 | previous, next console |
| cursor left/right, Home, End, Del | edit the command line |
| cursor up/down | older commands |
| TAB | complete the name of a file or directory |
| CTRL+C | stop the running command, or cancel the line |

Only the first console starts with a shell. On the others there's the prompt
`.` of a tiny loader. Type `lsh` there to load a shell.

The emulator uses some CTRL keys itself: CTRL+D removes the SD card (!) and
CTRL+R is reset. Start it with `-noemucmdkeys` to use them in LNG.

### Shell

```
command &            run in the background
command1 ! command2  pipe
command > file       write the output to a file (replaces an old one)
command >> file      append it
command < file       read the input from a file
cat games/*.txt      wildcards * and ?
```

CTRL+C stops everything that belongs to the command line: all programs of a pipe
or a whole script. Programs in the background and on other consoles go on. In
`vi` and `telnet` it's a normal key.

A script is a text file that starts with `#! sh -s`. `.lunixrc` is executed at
startup. `help sh` has the details.

### Files and directories

`/disk8` is the SD card or the folder of the emulator, so a complete path looks
like `/disk8/games/x.txt`. Other names belong to the current directory, and
every console has got its own one. `.` and `..` work everywhere.

- Names can have up to 39 characters, paths up to 64 (without `/disk8/`).
- `cp` and `mv` don't overwrite files, unless you use `-f`. But `>` does.
- A directory can be renamed, but not moved to another directory.
- Programs that aren't in the current directory are searched in the directory
  given by the environment variable `PATH`, usually `/disk8/`.

### Commands

| | |
|---|---|
| Files | `ls` `cat` `more` `cp` `mv` `rm` `touch` `vi` `hextype` |
| Directories | `cd` `pwd` `mkdir` `rmdir` |
| Text and pipes | `echo` `grep` `head` `tail` `sort` `wc` `tee` `buf` `expand` `uuencode` `uudecode` |
| Processes | `ps` `kill` `sleep` `sh` `true` `false` |
| System | `meminfo` `strminfo` `lsmod` `env` `uname` `uptime` `date` `time` |
| Console | `clear` `color` `beep` `help` |
| Network | `tcpip` `tcpipstat` `loop` `telnet` `connd` `httpd` `ftp` `popclient` |
| Scripts | `dir` `man` `sysinfo` `hello.sh` |
| Drivers | `x16rtc` (clock, started by `.lunixrc`) |
| Tests | `b-co` `b-cs` `testapp` |

`date` and `time` need the clock of the X16. The emulator's clock only shows the
right time with the option `-rtc`.

### Network

There's no driver for a serial interface or network card of the X16 yet, so LNG
can't talk to other computers. But the TCP/IP programs can talk to each other
with the loopback driver:

```
loop &
tcpip 1.2.3.4 &
connd 200 ls &
telnet 1.2.3.4 200
```

CTRL+X ends `telnet`.

## Limits

- The DOS of the SD card can handle only four open files at once, for all
  processes together. LNG waits up to 5 seconds for a free one and then reports
  "too many files".
- There's no memory protection. A program with a bug can crash the system.
- RS232 (`getty`, `microterm`, `slip`, `ppp`) and joysticks aren't supported yet.

## Documentation

| File | Contents |
|---|---|
| [kernel/x16/README](kernel/x16/README) | the port: disc, memory, RAM banks, KERNAL, timers |
| [kernel/README](kernel/README) | the kernel: variables, tasks, modules, format of programs |
| [apps/README](apps/README) | writing programs for LNG |
| [apps/README.tcpip](apps/README.tcpip) | TCP/IP |
| [CHANGES](CHANGES) | history of this port and of LNG |
| [TODO](TODO), [BUGS](BUGS) | open points |
| [README.original](README.original) | README of LNG 0.22 for C64, C128 and Atari |
| `help/` | the help pages, also shown by the command `help` |

| Directory | Contents |
|---|---|
| `kernel/` | the kernel, `kernel/x16/` is the part for this machine |
| `apps/` | commands |
| `scripts/`, `samples/` | shell scripts, example programs |
| `lib/`, `include/` | library and header files for programs |
| `devel_utils/` | assembler, preprocessor and linker, built by `make` |

## Other machines

The code for the C64, C128 and Atari has been removed here. It's still in the
original project, [ytmytm/c64-lng](https://github.com/ytmytm/c64-lng), and in
the history of this repository before stage 6.

## License

GNU General Public License version 2, see [COPYING](COPYING). There's no
warranty of any kind, see [WARNING](WARNING).

LNG was written by Daniel Dallmann, with contributions from Maciej Witkowiak,
Stefan Haubenthal, Alexander Bluhm, Ilker Ficicilar, Piotr Roszatycki, Paul
Daniels, Groepaz and others, see [CHANGES](CHANGES). The port to the Commander
X16 was written with the help of Claude, an AI model by Anthropic.
