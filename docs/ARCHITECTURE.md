# How HandsFlight works

HandsFlight is an AI agent for voice control and computer use: a person says or types what they need, and it works in the apps on the screen.

## The way of one request

1. **Ears** write down the words while the person is still speaking.
2. **Reflex** answers simple commands without a model: "open Safari", "scroll down", "stop".
3. Everything else goes to the **Brain**, a model that the person chose. It gets the words, one picture of the screen and a numbered list of the buttons and fields, and it answers with one action per line. Each action runs as soon as its line is complete. If the person turned on watching live, there are two ways (`LiveBrain.swift`). With "Same model", each question also carries up to three small pictures of what changed since the last answer. With a live model, one connection stays open (a WebSocket), and a small picture goes along it whenever the screen has changed, at most one a second. Each question brings a sharp picture of the screen as it is now. Where the service allows it, the pictures before it are taken out of the talk after each answer, so that it stays short; elsewhere a new connection takes over when the talk has become long. `RealtimeWire`, `GeminiWire` and `QwenWire` hold the words of the three kinds of service. Models that only take video answer by calling a function. When the line is not there within three seconds, or is lost, the usual model does the step.
4. The **Gate**, plain code without a model, checks every action first. Sending, paying, deleting, replacing, running code and the like wait for a clear yes for exactly that action. The one exception is Blender: when the person asked for something there, code that can only change the open scene runs at once (`SceneCode.swift`).
5. **Hands** press through the Accessibility of macOS first, so the pointer stays where it is, and use real mouse and key events when that is not possible. When a harmless press in a web page changed nothing at all, neither in the list nor in the picture, one real click on the same control follows by itself. Typed text is read back once, and only a clear "it is not there" goes to the Brain.
6. **Eyes** wait until the screen is quiet. Then the next step starts, or a last look tells whether the task is done.

## Remembered tasks

After a task that worked, the person can say "remember that". HandsFlight then keeps its steps (`Tape.swift`): what was pressed or written, by kind and exact name, and what showed that it had worked. A task is only kept when nothing in it was unclear. It has to be made of clicks, keys and words of the request itself, with a visible result after each step, and without help from the person's own hand. When the words name a line on the screen, such as "Room 12", and nothing shows that this line was the chosen one, the task is not kept either.

The same words then run these steps without the Brain (`Replay.swift`):

- Each step waits until its control is there, exactly once, in the same app. Then it goes through the same Gate and the same Hands as a step of the Brain. A yes is never stored, so a risky step asks each time.
- A step belongs to its place: the exact names beside and above a control, the line that had the focus when the words name it, and the window that a text goes into. "Invoice 13" is not "Invoice 12".
- After each step the screen has to show that it worked.
- When the person uses the mouse or the keyboard on the way, the Brain looks again and goes on.
- At the first difference the Brain goes on. It is told what is done already, so that nothing is done twice. After a risky step without a visible result nobody goes on: the person is told to have a look.
- After two such runs in a row the task is switched off, until the person has it remembered once more.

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
