# Messages between the core and the shell

See [WINDOWS.md](WINDOWS.md) for what the two programs are.

## Form

A message is: length of the JSON (32 bits, low byte first), length of the bytes behind it (the same), the JSON in UTF-8, the bytes. The JSON is one object of at most 8 MB. The bytes are a picture or sound, often none, and at most 64 MB. A head with larger numbers ends the program.

- `{"k": "map", "id": 7, ...}` asks for an answer.
- `{"re": 7, ...}` is the answer. `{"re": 7, "error": "a sentence for the person"}` when it did not work.
- `{"k": "input", ...}` without `id` wants no answer.

Each side counts its own `id` from 1. Answers may come in any order. An unknown kind gets an `error` when it has an `id`, and is left out otherwise. Unknown fields are left out. A field that is false, empty or unknown is not sent.

The first message of each side is `{"k": "hello", "wire": 1, "version": "0.1.0"}`. Another `wire` number: say so and end (the core sends a `state` with a `problem` and ends with code 2; after nonsense on the pipe with code 3, and with 0 when the shell has closed it). When the pipe closes, each side lets go of everything and ends.

**Values.** Times are seconds as numbers, read from the performance counter of Windows (`QueryPerformanceCounter / QueryPerformanceFrequency`). A point is `[x, y]` and an area is `[x, y, width, height]`, in physical pixels of the whole desktop, from the top left of the main screen. Pictures are RGBA, four bytes for a pixel, rows without gaps.

## Core → shell

### Eyes

- `eyes` `{"on": true, "maxSide": 1280}` → `{}`. Starts and stops the pictures of the screen with the window in front. While on, the shell looks about 15 times a second. The first picture after `eyes`, and the first one after `withheld`, is always sent, also when it is like the last one.
- `seen` `{"seq": 12}`. The core has taken that picture, or thrown it away. The shell never sends two pictures without a `seen` between them; what changed meanwhile comes with the next one.
- `jpeg` `{"size": [1280, 800], "quality": 0.7}` + the RGBA bytes → `{}` + the JPEG bytes.

### Controls

A **control**: `{"n": 12, "role": "button", "label": "Send", "value": "…", "area": [200, 100, 80, 40], "off": true, "focused": true, "secure": true, "multiline": true, "closesWindow": true, "menuKey": "ctrl+shift+w", "place": {"app": "Mail", "program": "olk.exe", "title": "Inbox"}}`. `role` is one of button, field, link, checkbox, menu, menuitem, tab, row, text, image, slider, popup, other. `value` has at most 80 letters and is never sent for a `secure` field. `off`: it cannot be used now. `place` is only sent by `at`. `selected` and `expanded` are only sent by `refresh`, and there as `true` or as `false`; missing means that the program does not tell.
`file`: only for something that stands for a file or a folder in the Explorer, on the desktop, or in a window for files: its real name on the disk with its ending, such as `invoice.pdf.exe`, because Windows hides endings. For a shortcut also what it starts: `Invoice.lnk > powershell.exe`. A folder has a `\\` at its end. `"?"` when the shell cannot find out: the core then asks before it opens it.

- `map` `{"budgetMs": 120}` → `{"seq": 5, "time": 12.5, "app": "Mail", "program": "olk.exe", "pid": 4711, "title": "Inbox", "window": [0, 0, 1200, 800], "controls": [...], "complete": true, "web": true, "ms": 41}`. The window in front with its open menus and dialogs. The shell keeps the last four maps, so that a number still means the same control. `complete` is false when the time ran out or the program shows no controls. `web`: a browser, or an app made of web pages. Such a page can say that it took a press and do nothing, so the core looks at what a press did and may click once more. Of a private window only `app`, `program`, `pid`, `title` and `window` come (`seq` and `time` may), without `controls` and without `complete`, so that the core can say why it does nothing.
  `map`, `front` and `at` also have `"win": 66214`, the number of the window that they speak of: the top-level window that would get the event, so an open menu or a dialog has its own.
- `refresh` `{"map": 5, "n": 12}` → `{"control": {...}}`, or `{}` when it is gone.
- `press`, `focus` `{"map": 5, "n": 12}` → `{"ok": true}`. Without moving the mouse. `press` is never `ok` for a field, and neither is when the program did nothing; the core clicks then. After 2 seconds without an answer to `press` the core takes it as pressed, because an app that opens a question often comes back only when it is answered.
- `setValue` `{"map": 5, "n": 12, "text": "…"}` → `{"ok": true}`.
- `at` `{"at": [300, 200]}` → `{"control": {...}}` or `{}`. In a private window the control is `other` without a label and has only its `place`.
- `front` → `{"app": "Mail", "program": "olk.exe", "title": "Inbox", "focused": {...}, "defaultButton": {...}, "dialog": true, "letters": [120, 0], "host": "mail.example.com", "window": [0, 0, 1200, 800]}`. Mostly under 15 ms: it is asked before every typed or pressed key. `defaultButton`: the one that Return presses. Only the dialogs of Windows itself tell it; when it is missing, Return may still press something. `dialog`: true when the window in front is a dialog (modal, or it says that it is one). A dialog without `defaultButton` makes the core ask before Return, because nobody can say what it presses. `letters`: how many letters the focused field has and how many of them are selected, `[0, 0]` for an empty one; not sent when the program does not tell, and never for a `secure` field. `host`: the site that a browser shows, taken from its address bar and never from the title; `""` for a page of no site; not sent when nobody knows. `window`: where the core scrolls when nobody said where. A quick program is not waited for, and a slow one for up to about 400 ms. When it does not answer in that time, or nobody can say what has the focus, or the core has not said yet whether the window may be seen, the answer is an `error`: the core does not press, click, drag or type then, asks again for up to 4 seconds, and gives the action up after that. Of a private window only `app`, `program` and `title` come.

`program` is the name of the exe in small letters. For an app from the Microsoft Store it is the exe of the app itself, not `applicationframehost.exe`.
The Explorer is many things, so its program says which: `explorer.exe` for a folder window, `explorer.exe#desktop`, `explorer.exe#taskbar` (with the tray), and `explorer.exe#dialog` for every dialog window of it (class `#32770`), such as the Run box. A classic console window (class `ConsoleWindowClass`) is the program that runs in it with `#console`, such as `cmd.exe#console`: the rules for consoles count there, and a private program stays private.

`menuKey` and all other shortcuts on the wire have the names of Windows: `ctrl+shift+w`. The core turns them into its own names (`Shortcut` in HandsCore).

`oneClick`: `true` beside `file` when this person has set Windows so that one click opens a file. Then a click on it is judged as a double click is.

`chrome`: `true` for a control of a browser that lies outside of every page: its toolbar, its menus and its own questions, such as whether another program may be opened. A drop-down list of a page is a window of its own and has it too. Only for browsers. Without it the control belongs to the page, or the shell could not tell.

### Hands

- `input` `{"e": [...]}`. Events, done at once and in this order:
  `{"t": "move", "at": [x, y]}`, `{"t": "down", "b": "left", "at": [x, y], "count": 1}`, `{"t": "up", ...}`, `{"t": "drag", "b": "left", "at": [x, y]}`, `{"t": "scroll", "by": [dx, dy], "at": [x, y]}` (pixels, positive is up and left; 120 wheel units for 100 pixels),
  `{"t": "key", "vk": 83, "down": true}` (virtual key code; the shell adds "extended" where the key needs it), `{"t": "text", "s": "é", "down": true}` (written as Unicode, for every keyboard layout). With `"key": true` a single letter is pressed with its real key instead, as a person does it, when the keyboard has one: Blender, games and remote desktops look at the key and not at the letter.
  `input` can have `"win": 66214`, and then it wants an answer. The shell looks once more right before the first event. A key or a text goes only when the window in front with the focus is that one. A click goes only when that window, or a menu that belongs to it, is what lies under the point. Otherwise nothing at all is sent and the answer is the `error` `moved`: the core looks again and lets the rules decide anew. A menu, a list or a dialog counts as known only when it was already open in the last `map`; what has opened since then lies in the way. A text is checked again before every letter: when the window changes in the middle, the rest stays unsent and `moved` comes with `"letters": 12`, how many UTF-16 units had gone out. Each letter waits until the window has taken the one before, 400 ms at most for a text; a window that did not answer in that time is not waited for again until it does. The shell then also lets go of everything that it held, and an `up` for something that is not held is never sent. The core sends `win` with every press, text and click that the rules have looked at; only moving the mouse, scrolling and letting go need none. The shell refuses a `down`, a pressed key and a pressed text without `win`, as `moved`. After a stop it sends no further letter of a text. The `up` that ends a drag has `win` too, the window where the drag began. Under its end must lie that window, or the one that `at` has told for this point, or, when `at` was not asked about it, the one of the last `map`. Otherwise the shell takes the mouse back to where the drag began, lets go there, and answers `moved`.
  The pill of the app itself is never in the way: when it lies at the point of a click, of the wheel or of `at`, it lets the pointer through for a quarter of a second, and what counts is the window below it.
- `release`. Let go of every held key and button, and take no `input` until `resume`.
- `resume` `{"stops": 3}`. Take input again. `stops` is how many `stopped` messages the core has seen. The shell obeys only when it has sent just as many, so that a stop that is still on its way always wins.
- While input is blocked, by a stop or by `release`, `press`, `focus` and `setValue` are not `ok`, and `activate`, `openURL`, `focusWindow`, `clipboardWrite` and an `input` with `win` get an `error`, such as `stopped`. `clipboardRestore` still works.
- `stroke` `{"letter": "s"}` → `{"vk": 83, "shift": true}`, or `{}` when this keyboard has no such key.
- `mayType` → `{"secure": true, "rewrites": true, "error": "…"}`. It is asked before every piece of text, click and key, and without an answer nothing is pressed. Mostly under 5 ms; a slow program is waited for up to about 400 ms. `secure`: a password field has the focus or the secure desktop is up. `rewrites`: an input method would change the letters. `error` in this answer, with or without the other two: nothing is pressed, and the sentence is for the person. Windows does not let us press here, for example in a program that runs as administrator; or the program in front did not answer in time or is hung, so nobody knows whether a password field has the focus. The shell never answers `secure` as false then. The core asks once more after a moment, and only then gives the action up.

### Programs and clipboard

- `apps` → `{"names": ["Calculator", …]}`: the names of the Start menu. The core picks the one that the person means, by the same rules as on a Mac, and then asks `findApp` for exactly that name.
- `findApp` `{"name": "word"}` → `{"app": {"name": "Word", "id": "…", "program": "winword.exe"}, "near": ["WordPad"]}`. `app` only when exactly one fits; up to three `near` ones otherwise.
- `activate` `{"app": "…"}` → `{}`. `app` is the `id` that `findApp` gave (not called `id` here, because that is the number of the message). Starts it or brings it to the front, and does not wait. The core sends it without a number, and then no answer comes.
- `isFront` `{"app": "…"}` → `{"ok": true}`.
- `openURL` `{"url": "https://…"}` → `{"ok": true}`. The core only sends http and https. With a browser in front, it opens in that one.
- `focusWindow` `{"name": "budget"}` → `{"ok": true}`.
- `clipboardWrite` `{"text": "…"}` → `{"count": 41, "token": 3}`. Keeps the old content in the shell under `token`, writes the text so that clipboard history and cloud sync leave it out, and tells the change count.
- `clipboardCount` → `{"count": 41}`. The core does not ask this today: it is told by `copied`.
- `clipboardRead` `{"count": 41}` → `{"text": "…"}`. What the person copied under this number, only asked while Blender is in front, for the check whether it could run as code there. The core does not keep, log or send it. `""` when it is no text. Without `text` when something else was copied since, when it is longer than 12,000 letters, when it is a text of ours, and when a password manager has marked it.
- `clipboardRestore` `{"token": 3, "ifCount": 41}`. Puts the old content back, unless somebody else has copied something since.

### Ears, keys and the window

- `mic` `{"on": true}` → `{"rate": 16000}`, or an `error` that the person can read. After that `sound` messages come, also when it is silent: after four seconds without one the core closes the microphone and opens it again. Without `on` it is closed. Only for `ears.kind` `service`, and only while the core listens.
- `key` `{"name": "OPENROUTER_API_KEY"}` → `{"key": "…"}` or `{}`. Asked right before a request that needs it. Never kept, never logged.
- `state` `{"phase": "acting", "heard": "…", "caption": "…", "question": {"id": "…", "text": "Send this mail?", "say": "yes, send", "expires": 81.2, "area": [...]}, "note": {"id": "…", "kind": "answer", "text": "…", "heard": "…", "area": [...]}, "level": 0.2, "steps": 3, "startedAt": 70.1, "usd": 0.0004, "at": [x, y], "problem": "…", "unsure": true, "wantsSilence": true, "deaf": true, "opening": true, "silent": true, "canGoOn": true}`. Everything the pill shows. `phase` is one of off, idle, hearing, thinking, acting, confirming, paused, failed. Sent when something changed, at most 30 times a second.

## Shell → core

- `frame` `{"seq": 12, "time": 12.5, "size": [1280, 800], "area": [0, 0, 2560, 1600], "dirty": [[...], …]}` + RGBA. A picture that differs from the last one. `area` is the screen it shows. `dirty`: the areas that changed; not sent when unknown.
- `still` `{"time": 12.6}`. The shell has looked, and nothing changed.
- `withheld`. A private window covers the screen, or the screen is locked. The last picture no longer counts.
- `eyesFailed` `{"error": "…"}`, `micFailed` `{"error": "…"}`.
- `person` `{"did": "click"}`: click, key, scroll, or `{"did": "move", "far": 40}`. Only the person's own hand, never our events. A click, key or scroll at most every 0.3 seconds. A movement counts from 12 pixels within half a second, a pause of 0.3 seconds begins a new one, and it is told again when it has gone twice as far, or after 0.3 seconds. `far` is the whole way of this movement, in pixels of a screen without scaling (at 200 % half of the physical ones).
- `stopped` `{"why": "escape"}`: escape (pressed twice within a second), button, shortcut or hang (a key or button of ours was held for three seconds while the core sent nothing). The shell has already blocked all input and let go of everything before it sends this. It may overtake pictures, sound and answers that still wait to be written, but never a `do` or a `session`: what the person asked for before the stop must not look as if it came after it.
- `copied` `{"count": 41}`. The clipboard has changed: its change count, never what is in it. Also sent once after `hello`. Not sent for what `clipboardWrite` and `clipboardRestore` do.
- `heard` `{"e": "partial", "utterance": 3, "text": "open the", "speechEnd": 12.4, "time": 12.5}`. Only for `ears.kind` `words`, where the shell sends words instead of sound, as in the practice tasks. `e` is one of started, partial, final, nothing. `speechEnd` is when the last word ended.
- `sound` `{"time": 12.5}` + 20 ms of 32-bit float samples, one channel. `time` is when the last sample was heard. The rate has to be 16000.
- `micChanged`. The microphone is another one now, or is gone. The core closes it and opens it again, several times if need be. After `micFailed` it does not: it stops listening and shows the `error`.
- `mayLook` `{"program": "chrome.exe", "title": "…"}` → `{"ok": true}` when it may be seen. Asked once for each program and title, and again after every `settings`. `{}` and `error` both mean "no answer yet, show nothing": before the first `settings` the answer is always `{}`, and so it is for a private window. `title` can be empty, for menus and the taskbar. For browsers it is the name that they tell screen readers, which also says when a window is private.
- `settings` `{...}`: see below. Sent after `hello` and after every change. A change counts from the next `session`, and for `mayLook` at once.
- `session` `{"on": true, "deaf": true}`. Start or end listening. `deaf`: for a typed request, without the microphone. The same again without `deaf` opens the microphone. The core tells with `state` when it is ready; what `do` asks for before that waits, unless a `stopped` or a `stop` comes behind it.
- `do` `{"what": "submit", "text": "…", "byHand": true}`, `{"what": "stop"}`, `{"what": "pause"}`, `{"what": "resume"}`, `{"what": "answer", "question": "id", "yes": true}`. `byHand`: the person pressed Return. Without it the text can be a request, but it never answers a question.
- `models` `{"provider": {...}}` → `{"models": [{"id": "…", "name": "…", "seesPictures": true, "thinking": "canBeOff", "lowestEffort": "low", "usdIn": 0.1, "usdOut": 0.4, "usdCachedIn": 0.01, "free": true}, …]}`. The shell keeps the entry that the person chooses and sends it back unchanged as `provider.info`; without it the core has to guess what the model can do. `model` may be missing here, because the person chooses it from this list.
- `check` `{"provider": {...}}` → `{"ok": true, "ms": 900}` or an `error`. One small question to the model, to show that key and model work.
- `checkKey` `{"provider": {...}}` → `{"ok": true, "left": 1.25}` when the service accepts the key, with the US dollars left on it if it says so; `{"refused": true}` when it does not; `{"untold": true}` when it answers everybody the same, with and without a key; or an `error` when nobody could say. Costs nothing. `model` may be missing.
- `checkEars` `{"ears": {...}}` → `{"ok": true, "ms": 400}` or an `error`. One made tone of a second goes to the speech service, never anything from the microphone. It may cost, and then counts toward the day. A server of the person's own can need up to two minutes for the first one, while it loads its model.
- `spent` → `{"today": 0.012}`.

**Settings**: `{"provider": {"name": "OpenRouter", "baseURL": "https://…/v1", "model": "…", "keyName": "OPENROUTER_API_KEY", "taskLimitUSD": 0.05, "dailyLimitUSD": 0.5, "info": {…}, "mayKeep": true}, "ears": {"kind": "service", "baseURL": "…", "model": "…", "keyName": "…", "language": "en", "usdPerMinute": 0.006}, "confirmSeconds": 20, "privateApps": ["…"], "ownShortcuts": ["ctrl+alt+space"], "folder": "C:\\Users\\…\\AppData\\Local\\HandsFlight"}`. `privateApps` is a list of names. Anything else there is an error: the core shows it as the `problem` of a `failed` state, looks at nothing and starts no session. The shell never writes over a settings file that it cannot read, and sends no settings from it. `mayKeep`: the person also allows services that keep what they are sent; not sent, only those that promise to keep nothing. `ears.kind`: `none`, `service` (any address with OpenAI's form, also a server of the person's own on this computer), `words` (see `heard`). For `service` only `baseURL` is needed. `keyName`: left out when the service wants no key. `language`: two letters, or left out when more than one is spoken. `usdPerMinute`: what the service takes; left out, the core counts 0.03 for one on the internet. A server on this computer or in the same home is free. `folder`: where the core keeps the day's spending and its log.
