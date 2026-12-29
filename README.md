# HandsFlight

**Open-source alternative to OpenAI Skydive for Mac.** Say it or type it, and your Mac does it. A small, private voice agent for computer use: offline with Ollama or LM Studio, or with your own key.

[![Film of HandsFlight, a voice agent for the Mac: it builds a 3D lighthouse in Blender from one sentence, adds trees and a house, then fills in a form and asks before it sends.](docs/pictures/handsflight-demo.webp)](docs/pictures/handsflight-demo.mp4)

<sub>A real recording on a Mac, cut and sped up in parts. The lighthouse took 10 seconds, the trees and the house 10 more, each for less than a tenth of a cent (DeepSeek V4.1 Flash through OpenRouter). The requests are typed here.</sub>

HandsFlight listens, looks at the screen, and clicks and types for you. A small pill at the bottom of the screen shows what it is doing, with a Stop button next to it.

- **You choose the model.** Your own offline model or a service with your own key, for listening and for thinking. No model comes with the app, and none is needed to try it: macOS brings its own speech recognition.
- **You stay in charge.** Before it sends, pays, deletes or runs something, it asks. (One exception: when you ask for something in Blender, it writes code that can only change the open scene.) Say "stop" or press Esc twice, and it ends. Click or type yourself, and it waits for you. Move the mouse, and it holds until your hand rests.
- **It is quick.** Simple commands need no model. For everything else, each step runs as soon as the model has written its line.
- **It is open.** Swift, and C# for the window on Windows. No third-party packages, MIT License.

![HandsFlight asks before it sends a message, with the buttons Yes and No. The window behind it is a drawing.](docs/pictures/page-asking.png)

## What you can ask

![Drawing: one small pill with lines to a 3D scene of a lighthouse, a spreadsheet, a web browser, a folder of pictures and a calendar.](docs/pictures/page-many.jpg)

<sub>A drawing of the idea: one pill for the apps you already have.</sub>

- "Open Notes and write a shopping list."
- "Find the invoice from Kumar."
- "Build a white lighthouse with a red roof on a green rocky island." (with Blender open)
- "Book a table: Maya, Friday, 7 pm, 2 guests, window seat. Then send it." It fills in the form, and asks before it sends.
- "Scroll down."

## What you need

- A Mac with macOS 26. Tried on Apple silicon only.
- To build it: the Command Line Tools (`xcode-select --install`) or Xcode 26.
- For anything beyond simple commands, a model that thinks:

| | Free, on your Mac | With your own key |
|---|---|---|
| **Listening** | The speech recognition of macOS, your own speech server, or a program of your own | OpenRouter, or any service with the OpenAI format |
| **Thinking** | Ollama, LM Studio, or any server with the OpenAI format | OpenRouter, or any service with the OpenAI format |

A model on your Mac needs memory next to your other apps: 16 GB is a good start, and 8 GB has not been tried. A service needs none.

Typing works without any listening. [How HandsFlight hears](docs/EARS.md) has the steps for your own speech model.

## Build and open

```bash
./scripts/build_app.sh --open
```

This makes `dist/HandsFlight.app` and opens it. Setup then leads you through four permissions, listening, thinking and a first try. All of it can be changed later.

![A page of Setup, light and dark: on this Mac or in the cloud, Ollama, LM Studio or another program.](docs/pictures/setup.png)

macOS ties the permissions to the signature of the app. With a free Apple account in Xcode the script finds your signature by itself, and the permissions last. Without one the app works too, but macOS asks for the permissions again after each build.

## Use it

- Click the pill, or press ⌃⌥L, and speak.
- Press ⌃⌥Space to type instead.
- "Stop", Esc twice, ⌃⌥. or the Stop button ends a task at once.
- "Continue" or the play button takes it up again.
- The shortcuts can be changed in Setup.

## On Windows

The Windows version is for testers. [docs/WINDOWS.md](docs/WINDOWS.md) has the steps to build it. What is different:

- Windows brings no listening that HandsFlight can use. Choose your own speech server or a service, or type. Typing needs neither.
- Ctrl+Alt+Space listens, Ctrl+Alt+T opens the field to type in, and Ctrl+Alt+. stops.
- The microphone is the only permission that Windows asks for.

## Privacy

With models on your Mac, nothing leaves it. With a service, that service gets what it needs to help: a picture of the screen, the names of the buttons, and your request, or the sound of your voice. Pictures and sound are never saved by the app. Windows of password managers are cut out of the picture, and so are banks and private windows when the title of the window shows it. The whole list is in [PRIVACY.md](PRIVACY.md).

## Limits

- This is a beta. Most tests run on a pretend Mac and with recorded or computer-made voices. On a real Mac, with typed requests, it did ten everyday tasks in Finder, Safari, Calculator, System Settings and other Apple apps right in 29 of 29 runs. A later round found one more fault; with that fixed, all ten were right again. The same tasks were used to find faults, so new ones may do worse.
- The Windows version is in `Windows/`. It passes its tests on one Windows computer, and nobody has used it for daily work yet.
- It makes mistakes, more with small models. Watch it when something matters.
- In Blender it builds something a little different each time. While the film above was made, five of nine builds were right at the end, and for the other four it said itself what was still missing.
- It works best in apps whose buttons have names for Accessibility. In others it has to go by the picture.
- A television or another person close by can be taken for you. A headset helps.
- When you ask it to fill in a form, the page sees each word as it is typed, also what the model found elsewhere on your screen.
- The questions before risky steps lower the risk of a wrong step. They cannot remove it. See [SECURITY.md](SECURITY.md).

## Take part

[CONTRIBUTING.md](CONTRIBUTING.md) tells how, and [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) explains how it works inside.

## Support

HandsFlight is free. If it helps you, you can [buy us a coffee](https://buymeacoffee.com/rosasynthesiz).

## License

MIT, see [LICENSE](LICENSE). Work of others that is part of the app is named in [NOTICE.txt](NOTICE.txt).

HandsFlight is an independent project. It is not affiliated with, endorsed by or sponsored by OpenAI.

Made by Rosa Synthesiz.
