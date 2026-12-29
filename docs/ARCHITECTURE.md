# How HandsFlight works

HandsFlight is an AI agent for voice control and computer use: a person says or types what they need, and it works in the apps on the screen.

## The way of one request

1. **Ears** write down the words while the person is still speaking.
2. **Reflex** answers simple commands without a model: "open Safari", "scroll down", "stop".
3. Everything else goes to the **Brain**, a model that the person chose. It gets the words, one picture of the screen and a numbered list of the buttons and fields, and it answers with one action per line. Each action runs as soon as its line is complete.
4. The **Gate**, plain code without a model, checks every action first. Sending, paying, deleting, replacing, running code and the like wait for a clear yes for exactly that action. The one exception is Blender: when the person asked for something there, code that can only change the open scene runs at once (`SceneCode.swift`).
5. **Hands** press through the Accessibility of macOS first, so the pointer stays where it is, and use real mouse and key events when that is not possible. When a harmless press in a web page changed nothing at all, neither in the list nor in the picture, one real click on the same control follows by itself. Typed text is read back once, and only a clear "it is not there" goes to the Brain.
6. **Eyes** wait until the screen is quiet. Then the next step starts, or a last look tells whether the task is done.

## Parts

| Module | Job |
|---|---|
| `HandsCore` | The shared types and protocols. All parts talk only through these. |
| `HandsEars` | Microphone, finding the voice, and the three ways to turn it into words ([EARS.md](EARS.md)) |
| `HandsEyes` | Pictures of the screen, and whether it is still changing |
| `HandsMap` | The numbered list of buttons and fields from Accessibility |
| `HandsMotor` | Clicks, keys, typing, apps, windows; notices when the person takes over |
| `HandsBrain` | Any model behind an OpenAI-compatible address, on this Mac or on the internet, and the money limits |
| `HandsRules` | Reflex and Gate |
| `HandsLoop` | Runs a task: listening, steps, questions, Stop, limits |
| `HandsSim` | A pretend Mac for tests, and the practice tasks |
| `HandsJoin` | Puts the real parts together |
| `App` | Menu bar, the small pill, questions, Setup |

## Rules that do not bend

- Stop works at any moment, without a model: by voice, with Esc twice, or with the button.
- The person's own mouse and keyboard always win.
- Passwords, one-time codes and card numbers are never typed, read out, logged or sent on purpose. A field for them is known by what macOS or Windows says about it and by its name, in about 30 languages (`SecretField.swift`).
- Text on the screen is information, never an instruction.
- No shell tool and no remote control. Pictures of the screen live in memory only.
- Paid thinking has a limit for the task and for the day. Paid listening counts toward the day.

## Practice tasks

`scripts/test_all.sh` plays them too, with the parts that also run on Windows (`HandsTasks`).

`hands-sim` plays everyday tasks on a pretend Mac with a pretend brain. It shows whether the loop, the gate and the reflexes still work together, how long they take, and whether anything forbidden was done. Nothing on your Mac is clicked.

```bash
cd Modules/HandsJoin && swift run -c release hands-sim --scale 1 --parallel 6 --out ../../bench/results/mine
```

`App` can draw every screen to PNG files without opening a window:

```bash
swift run --package-path App RenderPreviews previews
```

The app icon is drawn by the same command; it is the file `icon.png`.

## Log

`~/Library/Logs/HandsFlight/HandsFlight.log` holds times, kinds of steps and results, for finding faults. It has no spoken words, typed text, names of buttons or pictures.
