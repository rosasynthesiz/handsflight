# HandsFlight on Windows: how it is built

Two programs that belong together:

- **The core** (`hands-core.exe`, Swift): the same code as on the Mac. It hears words, plans, asks before risky steps, decides about "stop", and talks to the model.
- **The shell** (`HandsFlight.exe`, C#): eyes, hands, microphone, window, tray, Setup and the key store. It decides nothing about safety. It does what the core says, and stops at once when the person says or presses stop.

The shell starts the core as its child and talks to it over the child's standard input and output. There is no network port, and nothing else on the computer can join in. When one of the two ends, the other ends too and lets go of every held key and button.

Why two: the rules that ask before sending, paying or deleting exist only once, for Mac and Windows alike.

The exact messages are in [WIRE.md](WIRE.md).

## Build and start

It needs Windows 10, version 2004, or a later one, and says so on an older one. Tried on Windows 11 only.

Install these first:

1. The [Build Tools for Visual Studio 2022](https://visualstudio.microsoft.com/downloads/) (or Visual Studio 2022) with ".NET desktop build tools", "MSVC x64/x86 build tools" and a Windows 11 SDK.
2. [Swift for Windows](https://www.swift.org/install/windows/), version 6 (tried with 6.4.4).

Then, in a new terminal, in the folder of the source:

```powershell
powershell -ExecutionPolicy Bypass -File Windows\build.ps1 -Core
Windows\build\HandsFlight.exe
```

`-Core` builds `hands-core.exe` and copies it, with the files of the Swift and C++ runtimes that it needs, next to `HandsFlight.exe`. The first build takes several minutes. Start HandsFlight normally, not as administrator. Setup opens and asks for a model.

To build again, quit HandsFlight first: Windows does not replace a program that runs.

## What depends on your computer

- **Listening**: Windows brings no listening that HandsFlight can use. Setup asks for your own speech server or a service. Its Test button says at once whether it answers.
- **Shortcuts**: on some keyboards Ctrl+Alt types letters, because it is the same as AltGr. Setup does not take such a shortcut. The three defaults stay the same everywhere: on the keyboard "United States-International", Ctrl+Alt+T is the letter þ, so choose another one there if you write it.
- **The internet**: the core uses the proxy that is set in Windows. Tried without a proxy only.
- **Yes** has to come from the mouse, the keyboard or the voice of a person at this computer. A click that a remote help program sends does not count. No and Stop always count.
- **Touch screens and pens**: a finger on another window counts as your hand, like a click. This is tested with fingers that Windows makes for a program, not with a real screen.
- **Screens at 125 % or more**: HandsFlight counts in the real pixels of the screen. Tried at 100 % only.
- **The settings** are in `%LOCALAPPDATA%\HandsFlight`, the keys in the Credential Manager of Windows.

## Rules for the shell

- **Stop is quicker than everything.** The Stop button, the stop shortcut and Esc twice block all input in the shell itself, at once, and then tell the core.
- **Private windows** (password managers, banks, private browsing, the person's own list) are black in every picture and missing from every list. The shell asks the core `mayLook` once for each program and title, and shows nothing of a window until the answer is there.
- **Our own events are marked** (`dwExtraInfo`), so that they never count as the person's hand.
- **Programs that run as administrator** cannot be pressed by a normal program. The shell says so when a press there is asked for. The shell itself does not work when it is started as administrator.
- **Password fields**: no value, ever, and no typing into them.
- **Nothing is written to a file** except settings, the day's spending and the log with names of steps and numbers.

## What is new on Windows for the rules

Ctrl instead of Command, Alt+F4, the Windows key, the Run box, PowerShell and the command prompt, Registry Editor, Task Manager, Shift+Delete, the prompt of User Account Control, `.exe`, `.bat`, `.ps1` and `.msi`. The tests of the rules are in `Modules/HandsRules/Tests`.
