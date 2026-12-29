# Privacy

HandsFlight has no server, no account and no statistics. Nobody but the services that you choose yourself gets anything from it.

## What leaves your Mac

| You choose | What is sent | To whom |
|---|---|---|
| Listening with macOS, or a program of your own | nothing | nobody |
| Listening with your own server | sound with a voice in it | the address you entered |
| Listening with a service | sound with a voice in it, one sentence at a time | that service |
| Thinking on this Mac | nothing | nobody |
| Thinking with a service | your request, a picture of the screen, the title of the window, the names and contents of the buttons and fields in it, and the steps so far | that service |
| Watching the screen live with a service, off until you turn it on | the same, and pictures of what changes on the screen while a task is at work | that service |

Simple commands such as "scroll down" or "open Notes" are done without any model.

**When people talk near the open microphone:** words that could be meant for the app are sent to the model that thinks, as text, to find out whether they were. A sentence counts as a request right away, and a picture of the screen goes with it, when it sounds like a command and one of these is true:

- It names HandsFlight, or it is a simple "open Notes".
- It names an app in another way.
- It is, word for word, a task that you had it remember. It runs without a model, and a picture is sent only when the model has to take over.
- It is only about things on a computer, such as "make it bigger" or "check the mail". Said to somebody in the room, it looks the same to the app.
- You turned listening on, or a task ended, less than 20 seconds ago. In this time the picture goes with every clear sentence that does not follow other talk, so that the answer comes faster, also when it then turns out to be meant for somebody else.
- The model runs on your Mac.

After you paused a task, or stopped one less than 30 seconds ago, or when the sentence is much quieter than your last requests, only the first of these counts. Everything else is then sent as text first. What you say in the same breath as "wait" or "pause" is kept with the task, and is sent with it when you say "continue".

Turn listening off when you do not need it.

**When it watches live**, there are two ways, and you choose one in Setup:

- **Same model:** each step of a task takes along up to three small pictures of what changed since the step before. With a model on this Mac they stay here.
- **A live model:** a picture goes out whenever the screen changes, up to one a second. The connection opens with your request and closes about 30 seconds after the last task; nothing about your screen goes along it in that time. When it does not work, the usual model gets one picture for each step. When you turn it on, Setup opens the connection once to see if it works, and sends nothing about you or your screen.

In both, pictures are taken only while a task is at work, and the pill shows "Live" as long as that is so. It stops when the task ends, when it asks you something, and when you pause it, click or type yourself. The same windows are cut out as in every other picture.

## What is never sent on purpose

- What stands in fields for passwords, one-time codes and card numbers, when the system or the name of the field shows what it is for. HandsFlight knows such names in about 30 languages. A field whose name is not among them counts as a normal one.
- Windows of password managers, and browser windows whose title shows the saved passwords or the page of a password manager. They are cut out of the picture. While such a window is open, windows of the same app without a title, such as its menus, are cut out too.
- Windows of banks and of private browsing, when the title of the window shows it. A bank that HandsFlight does not know by name, or a private window that does not say so in its title, is not cut out.

You can add apps and words of your own. Make the file `~/Library/Application Support/HandsFlight/config.json` and open the app again:

```json
{ "privateApps": ["com.example.diary", "medical"] }
```

Each entry is the identifier of an app, or a word that stands in the title of the window. If the file has a mistake, HandsFlight says so, and does not listen or act.

A picture is a picture: what you leave open on the screen in other apps can be read in it. This includes numbers and codes in a normal window.

## What stays on your Mac

- **Settings**, in `~/Library/Preferences/io.github.handsflight.HandsFlight.plist`.
- **Keys**, in `~/Library/Application Support/HandsFlight/keys.env`, readable only by your user. A key goes only to its own service. Setup asks that service once whether it is right.
- **The money count** of the day, next to the keys.
- **The tasks that you had it remember**, in `~/Library/Application Support/HandsFlight/jobs.json`, readable only by your user. For each one: your request as you said it, the app, the steps with the names of the buttons and fields they used, and when and how often it ran. What it typed is kept only when the words were in your request. Names of windows and of other things on the screen, by which it sees that it is in the right place and that a step has worked, are kept as numbers and not as text. Nothing is remembered until you ask for it, and "Remembered tasks…" in the menu removes one or all of them.
- **A log**, in `~/Library/Logs/HandsFlight`, with times, kinds of steps, shortcuts, costs, the app a step was in, the company that answered, how many words were heard and how loud, and why listening failed, without an address. It has no words, no typed text and no pictures.

When you listen with macOS, its speech recognition on this Mac is told the names of your apps and the title and the words on buttons, links, tabs and menus of the window in front, so that it hears names right; they are never saved or sent, and none come from windows that are cut out.

While it works in Blender, HandsFlight looks at the text you copied last, because Blender can run text as code. This happens on your computer, and the text is not saved, logged or sent. On a Mac this is only done when macOS allows it without asking you, and on Windows not when a password manager has marked the text as private. Otherwise HandsFlight asks you before it goes on.

Sound and pictures of the screen are never saved, and neither is what you say, except the requests that you have it remember.

To remove everything, delete the app, that file and these two folders. A model that Setup downloaded belongs to Ollama: `ollama rm gemma4:e4b-it-qat` removes it.

## On Windows

Everything on this page counts for the Windows version too, with these differences:

- Windows brings no listening that HandsFlight can use. You choose your own server or a service, or you type.
- **Settings** are in `%LOCALAPPDATA%\HandsFlight`, in `settings.json` and `window.json`. The money count of the day (`spend.json`), the remembered tasks (`jobs.json`) and the log (`HandsFlight.log`) are there too.
- **Keys** are in the Credential Manager of Windows, under names that begin with `HandsFlight/`.
- Your own list of private apps is `privateApps` in `settings.json`. Each entry is the name of a program, such as `diary.exe`, or a word that stands in the title of the window. If the file has a mistake, HandsFlight says so, and does not listen or act.
- To remove everything, delete the app, that folder, and the keys in the Credential Manager.

## The services

Each service has its own rules for what it keeps. With OpenRouter, HandsFlight asks for companies that keep nothing and do not learn from your data. You can switch this off in Setup, for example for free models, which often keep what they get. OpenRouter does not offer this choice for live models, so a live model may be with a company that keeps what it gets. With a free key from Google, Google may use what it gets to improve its products. Requests to OpenRouter carry a random number that is new each time the app opens. It keeps them with one company, which makes answers quicker, and says nothing about you. When an answer is slow to begin, HandsFlight takes a new number and sends the same request once more, with its picture. Another company may then get it, and both may charge.
