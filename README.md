# Threadripper Engine (post-reset)

![version](https://img.shields.io/badge/version-0.5.3-red)
![psych](https://img.shields.io/badge/based%20on-psych%20engine%201.0.4-blueviolet)
![haxe](https://img.shields.io/badge/haxe-4.3.4%2B-orange?logo=haxe&logoColor=white)
![lime](https://img.shields.io/badge/lime-funkin%20fork-green)
![openfl](https://img.shields.io/badge/openfl-funkin%20fork-blue)
![flixel](https://img.shields.io/badge/flixel-funkin%20fork-lightblue)
![platforms](https://img.shields.io/badge/platforms-windows%20%7C%20linux-lightgrey)
![license](https://img.shields.io/badge/license-apache%202.0-yellow)

ok so the old threadripper engine (fnf-table-engine) got cancelled. it was built on js engine / psych 0.6.3 and it got way too messy to keep going so i nuked it and started over from zero

this one is a fork of **Psych Engine 1.0.4**. same psych you know, lua and hscript and mods all still work, but the note system got ripped out and replaced with a way faster one so it can actually run the insane spam charts without dying

exe is `ThrEngine.exe`

still wip, expect stuff to break

# PLEASE DO NOT MAKE MOBILE PORTS!!! WE HATE MOBILE USERS.

## whats different from psych

### the notefield
this is the big one. all the code is in `source/notefield`

- notes arent `Note` objects anymore. theyre packed into flat arrays (`NoteStore`) and drawn as flixel quads by `NoteLayer`, so a chart with millions of notes doesnt make millions of sprites
- **note stack merge**: notes in the same lane that are basically on top of each other get drawn as one
- **note draw skip**: notes closer than X px on screen just get skipped when drawing, nobody can see them anyway
- **note streaming**: big charts load in the background while you play instead of all at once. auto mode only kicks in around 500k+ notes, and theres a stream ahead setting for how far ahead it keeps stuff loaded
- **chart load threads**: the note cache gets built on multiple threads. 0 = picks from your cpu
- **show note stats**: shows rendered / skipped notes, memory and stream state while playing
- if a chart cant go through the notefield it falls back to normal psych notes

### .thr charts
custom chart format, its basically a zip with binary note data inside. way smaller and faster to read than json

- can be stored, deflate, lzma or zstd (lzma and zstd are compiled in as native c code, see `source/notefield/native`)
- old `.tbl` files from pre-reset thr still load, they just get renamed to `.thr`
- the chart editor can save as json, compressed json or .thr

### per song cache
after a chart gets parsed once it gets saved to `data/<song>/<song>-cache.thrc` so the next load is way quicker. one cache per song, no more giant global cache file lol

### split charts
you can have multiple charts in a songs folder and with **Run Split Charts** on they all play at once layered on top of each other. the editor can also bundle all the split charts into one .thr (`song.thr#2` = second chart in the bundle)

### performance stuff
- **Characters & BG** toggle, turns off the characters and the stage. good for spam charts, nobody is looking at bf anyway
- **Uncapped Framerate**, runs as fast as your pc can go
- faster loading, multithreaded loading is on by default
- fps counter shows actual ram usage

### chart editor
- doesnt make a MetaNote for every note anymore, it packs the whole chart and only makes notes near the screen (39m MetaNotes used to eat like 24gb of ram lmao)
- notes get drawn off a few shared sprites instead of one sprite each so its not laggy on big charts
- chart saving runs on its own thread so the editor doesnt freeze when saving big stuff
- nps graph
- section tools: flip section, clear left / right, random, add jacks, copy into next, delete A to B
- **Chart Editor Font** option, makes the tiny editor text bigger

### scripting
- lua and hscript work like normal psych
- codename style `.hx` scripts work too (in `scripts/` and `data/<song>/`). if it looks like psych code it just runs as normal hscript
- new lua stuff: `getGameMemory()`, `getCpuUsage()`, `getGpuUsage()`, `getCpuTemp()`, `getCpuTempSource()`. they give -1 if it cant tell (and rn its windows only so its -1 everywhere else)

## compiling

you need haxe 4.3.4 or newer and git. get haxe from [haxe.org](https://haxe.org/download/)

### libraries
the engine uses FunkinCrew's forks of lime, openfl, flixel, flixel-addons and hxcpp now (same ones base game fnf uses), all pinned in `hmm.json`

in the threadripper folder run:
```sh
haxelib install hmm
haxelib run hmm install
```

full list:
- lime, openfl, flixel, flixel-addons, hxcpp, funkin.vis, grig.audio (FunkinCrew forks)
- flixel-tools 1.5.1, hscript-iris 1.1.3, tjson 1.4.0, hxdiscord_rpc 1.2.4
- hxvlc (lunartisticz fork), hxflac (GreenColdTea), flxanimate (Dot-Stuff), linc_luajit (superpowers04)

### lime rebuilding
the specific fork of lime used here has specific submodules that are used for flac decoding. by default, these don't get downloaded when cloning it, so you have to do this as well, otherwise itll give an error about not having a few files when you rebuild lime:
```
cd ./haxelib/lime/git
git submodule update --init --recursive
```
(if u installed globally its `<your haxelib folder>/lime/git` instead)
after that, cd back to the threadripper source and run `lime rebuild cpp` 
if it still says an error about the files not being found, you messed it up. if it gives an error about another haxelib, you have to delete the .haxelib folder and redo the process from the beginning

#### hxcpp from git
since hxcpp comes from git u gotta compile its build tool once or nothing builds:
```sh
cd .haxelib/hxcpp/git/tools/hxcpp
haxe compile.hxml
```
(if u installed globally its `<your haxelib folder>/hxcpp/git/tools/hxcpp` instead)

### windows
you need visual studio (2022 community is fine) with the **MSVC C++ build tools** and a **windows 10/11 sdk**. without msvc it wont build at all

#### stuff that breaks on windows
- **C1001 internal compiler error**: msvc is running out of memory. do this before building:
  ```
  set HXCPP_COMPILE_THREADS=2
  ```
- **dont use HXCPP_OPTIMIZE_LINK**, it makes msvc crash
- weird PCH / obj errors after updating stuff: delete `export/release/windows/obj` and build again. it takes longer but it fixes it

### mac

havent tested mac at all so idk if it works. nothing in the code is windows only except the cpu/gpu/temp stats (they just return -1 on mac) so it should be fine in theory

install xcode (or at least the command line tools)

```
xcode-select --install
```

then set up haxelib and build

```
mkdir ~/haxelib && haxelib setup ~/haxelib
```

### linux

kinda tested? not really. same deal as mac, the stats lua functions give -1 here

you need g++, git, haxe and the vlc dev stuff for videos, plus the x11 libs since the memory counter links `-lX11` and `-lXrandr`

ubuntu / debian:
```
sudo add-apt-repository ppa:haxe/releases -y
sudo apt update
sudo apt install haxe g++ git libvlc-dev libvlccore-dev libx11-dev libxrandr-dev -y
```

arch:
```
sudo pacman -Syu haxe git gcc vlc libx11 libxrandr --noconfirm
```

then

```
mkdir ~/haxelib && haxelib setup ~/haxelib
```

precompiled headers are off on linux in Project.xml so the first build is slow, thats normal

## FOR COMPILING (Windows, macOS, Linux)

Run:

```sh
haxelib run lime test cpp -final -64
```

## credits

- **ShadowMario** and the whole **Psych Engine** team, this is all built on top of their engine so go show them some love
- **Leather128** and **Leather Engine**, the extra keys noteskin, splashes and layouts are theirs: https://github.com/Leather128/LeatherEngine (GPL-3.0)
- lzma sdk by igor pavlov and zstd by facebook, both bundled in `source/notefield/native`
- me (bu) for everything else

license is in `LICENSE.md`, same as psych

this repo looks so bad rn im sorry :sob:
i luv my gf
