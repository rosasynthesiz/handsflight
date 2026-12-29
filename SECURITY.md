# Security

HandsFlight can see the screen and use the mouse and the keyboard, so reports about safety come first.

## Report a problem

Please report it privately: on GitHub open the **Security** tab of this repository and choose **Report a vulnerability**. Tell us what you did, what happened, and which version you used. Please leave private data out of the report. We answer as soon as we can, and we name you in the notes of the fix if you like.

## What we want to hear about

- An action that should ask first and did not: sending, paying, deleting, replacing, running code, sharing, changing security settings.
- Text on a web page, in a mail or in a file that makes the app do something the person did not ask for.
- A key, a password or private text that goes somewhere it should not.
- Anything that keeps the microphone or the screen open after Stop, Quit or a failed start.

## How the app protects the person

- Plain code, not a model, checks every step before it is done. Risky steps wait for a clear yes for exactly that step. One kind of code runs without a question: when you ask for something in Blender, code that can only change the open scene. It cannot reach files, the internet or the settings, and it deletes only when you asked for that.
- A remembered task goes through the same checks. Your yes is never remembered, so risky steps ask each time.
- Stop works at any time without a model: say "stop", press Esc twice, or click Stop.
- The person's own mouse and keyboard always win.
- Text on the screen counts as information, never as an instruction.
- There is no shell tool and no remote control.
- Pictures of the screen live in memory only. The log holds times and kinds of steps, no words.
- Paid thinking has a limit for each task and for each day. Paid listening counts toward the limit of the day.

These checks lower the risk; they cannot remove it. Look at what the app is doing when you use it with something that matters.
