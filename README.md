# HandsFlight

**Open-source alternative to OpenAI Skydive for Mac and Windows.**

HandsFlight is an AI desktop agent for hands-free voice control and computer use. Tell it what you need, and it clicks, types and works in the apps you already have. It asks before it sends, pays or deletes, and it runs with offline AI or your own API key.

macOS 26 · Windows 10 (version 2004) or later · MIT License

![Film of HandsFlight, an AI agent that controls the Mac: it builds a 3D lighthouse in Blender from one sentence, adds trees and a house, then fills in a form and asks before it sends.](docs/pictures/handsflight-demo.webp)

<sub>A real recording, cut and sped up in parts. The requests are typed here; you can speak them too. With a cloud model, the lighthouse took 10 seconds and the trees and the house 10 more, each for less than a tenth of a cent.</sub>

[Get started](#get-started) · [What you can ask](#what-you-can-ask) · [Privacy](#privacy) · [Windows](#windows) · [Status and limits](#status-and-limits)

## Highlights

- **Works in your apps.** It looks at the screen and uses the buttons, menus and fields that are already there. Nothing to set up in each app.
- **Offline AI or your own API key.** You choose the model, for listening and for thinking. With offline AI, nothing leaves your computer.
- **Can watch the screen live.** Turn it on, and the model also sees what happens between two steps. This works with the model you already have, offline AI too, or with a live model: GPT Realtime, Gemini Live or Qwen Omni. Off until you choose it.
- **Asks before risky steps.** It waits for your yes before it sends, pays, deletes or runs something. [Safety](SECURITY.md) has the details and the one exception.
- **Stops at once.** Say "stop", press Esc twice or click the Stop button. Click or type yourself, and it waits for you.
- **Fast.** Simple commands run without a model. For everything else, each step starts as soon as the model has written its line.
- **Remembers a task that worked.** Say "remember that" or click the bookmark. The same words then do it again at once, without a model.
- **Shows what a task took.** Time and cost stand beside the answer: “4.2 s · $0.0002”.
- **Private.** No account, no tracking, no server of ours. You set a money limit for each task and each day.
- **Native and small.** Swift, with a C# window on Windows. No third-party packages. MIT License.

![HandsFlight asks before it sends a message, with the buttons Yes and No. The window behind it is a drawing.](docs/pictures/page-asking.png)

## What you can ask

![Drawing: HandsFlight at work in a 3D scene, a spreadsheet, a web browser, a folder of pictures and a calendar.](docs/pictures/page-many.jpg)

<sub>A drawing of the idea: one assistant for all your apps.</sub>

| In | Say or type |
|---|---|
| Blender | "Build a white lighthouse with a red roof on a green rocky island." |
| A drawing app, such as Canva | "Draw a portrait of the woman in this photo on the empty page." |
| A web form | "Book a table: Maya, Friday, 7 pm, 2 guests, window seat. Then send it." |
| Safari | "Go to apple.com and open the Mac page." |
| Finder | "Switch this window to list view." |
| System Settings | "Show me the Displays settings." |
| Anywhere | "Scroll down." "Open Calculator." "Stop." |

## Get started

You need a Mac with macOS 26 and the Command Line Tools (`xcode-select --install`) or Xcode 26. For Windows, see [below](#windows). For now, you build the app from source, with one command:

```bash
./scripts/build_app.sh --open
```

This builds `dist/HandsFlight.app` and opens it. Setup then guides you through four permissions, your choice of AI for listening and thinking, and a first try. You can change all of it later.

![Setup of HandsFlight in light and dark: offline AI on this Mac, or a cloud service with your own API key.](docs/pictures/setup.png)

**Choose your AI**

| | Offline AI, free | Your own API key |
|---|---|---|
| **Listening** | The speech recognition of macOS, or your own speech server | Any service with an OpenAI-compatible API |
| **Thinking** | Any local server with an OpenAI-compatible API, such as Ollama or LM Studio | Any service with an OpenAI-compatible API |
| **Watching live**, if you want it | The same model, when it sees pictures | The same model, or a live one: GPT Realtime, Gemini Live, Qwen Omni Realtime |

- You can try it on a Mac without any model: macOS brings its own speech recognition, and simple commands need nothing else.
- Offline AI needs memory next to your other apps. 16 GB is a good start; 8 GB has not been tried.
- Without watching live, the model gets one picture of the screen for each step. With it, the same model also gets up to three small pictures of what changed since its last answer. A live model gets a picture whenever the screen changes, up to one a second, over one open connection. Setup has the switch on the page "Which model?".
- Working where others can hear you? Type instead. Everything works by keyboard too, with the microphone closed.
- [How HandsFlight hears](docs/EARS.md) has the steps for your own speech model.

macOS ties the permissions to the signature of the app. With a free Apple account in Xcode the script finds your signature by itself, and the permissions last. Without one the app works too, but macOS asks for the permissions again after each build.

## How to use it

| | Mac | Windows |
|---|---|---|
| **Speak** | Click the pill, or ⌃⌥L | Click the pill, or Ctrl+Alt+Space |
| **Type** | ⌃⌥Space | Ctrl+Alt+T |
| **Stop** | "Stop", Esc twice, ⌃⌥. or the Stop button | "Stop", Esc twice, Ctrl+Alt+. or the Stop button |
| **Go on** | "Continue" or the play button | "Continue" or the play button |
| **Remember** | "Remember that" or the bookmark, after a task | "Remember that" or the bookmark, after a task |

The pill is the small bar at the bottom of the screen. It shows what HandsFlight is doing. The shortcuts can be changed in Setup.

**Tasks it remembers** run without a model as long as you use the same words. HandsFlight looks before and after each step. When the app looks different, or something else is in front, your model takes over and does what is still missing. Risky steps ask you every time. You can say "forget that" right after a task, or see the whole list with "Remembered tasks…" in the menu.

It remembers tasks of up to eight clicks, keys and texts, and only text that was in your own request. Tasks on web pages and in Blender cannot be remembered yet. When one cannot, it says why.

## Windows

[docs/WINDOWS.md](docs/WINDOWS.md) has the steps to build it, for Windows 10 (version 2004) and later. Two things are different:

- For listening, choose your own speech server or a service with your API key. Typing needs neither.
- The microphone is the only permission that Windows asks for.

## Privacy

With offline AI, nothing leaves your computer. With a cloud service, that service gets what it needs to help: a picture of the screen, the names of the buttons, and your request, or the sound of your voice. If you turn on watching live, it also gets pictures of what changes on the screen while a task is at work, and the pill shows "Live". The app never saves pictures or sound. Windows of password managers are cut out of the picture, and so are banks and private windows when the title of the window shows it. The whole list is in [PRIVACY.md](PRIVACY.md).

## Status and limits

HandsFlight is new: this is version 0.1, the first one.

- **Tested on a Mac:** ten everyday tasks in Finder, Safari, Calculator, System Settings and other Apple apps, with typed requests: 29 of 29 runs were right. The same tasks were used to find faults, so new ones may do worse. Most other tests run on a pretend Mac and with recorded or computer-made voices. Tried on Apple silicon only.
- **Tried by voice** by one person on one Mac: the last five spoken requests were all finished, one of them only after a click on Continue.
- **Tested on Windows:** it passes its tests on one Windows 11 computer. Nobody has used it for daily work yet.
- **Watching live** is new. With the usual model it was tried once with drawn pictures: three numbers came up one after the other and were gone, and the model named all three. The live models of GPT, Gemini and Qwen pass their tests with a test server, and have not been tried with the real services yet. When a live connection does not work, the usual model does the steps.
- **Remembered tasks** are new too. On Windows, two tasks were done once by a real model in our own test window and then run from memory: both were right, in 0.7 and 0.3 seconds instead of 3.7 and 2.4. On a Mac they have run in tests with a pretend desktop only, and nobody has used them in everyday apps yet.
- **Drawing** is new as well. On a Mac it was tried with one photo in Canva: a clear likeness, 731 lines in 58 seconds. It traces the lines of the picture and draws in one colour. On Windows it has only passed its tests.
- **In Blender** it builds something a little different each time. While the film above was made, five of nine builds were right at the end, and for the other four it said itself what was still missing.
- It makes mistakes, more with small models. Watch it when something matters.
- It works best in apps whose buttons have names for Accessibility. In others it has to go by the picture.
- A television or another person close by can be taken for you. A headset helps.
- When it fills in a form, the page sees each word as it is typed, including anything the model took from elsewhere on your screen.
- The questions before risky steps lower the risk of a wrong step. They cannot remove it. See [SECURITY.md](SECURITY.md).

## Contributing

[CONTRIBUTING.md](CONTRIBUTING.md) tells how, and [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) explains how it works inside.

## Support

HandsFlight is free. If it helps you, you can [buy us a coffee](https://buymeacoffee.com/rosasynthesiz).

## License

MIT, see [LICENSE](LICENSE). Work of others that is part of the app is named in [NOTICE.txt](NOTICE.txt).

HandsFlight is an independent project. It is not affiliated with, endorsed by or sponsored by OpenAI.

Made by Rosa Synthesiz.
