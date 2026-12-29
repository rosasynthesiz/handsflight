# Help to build HandsFlight

Thank you for looking in. Bug reports, tests, translations and fixes are welcome.

## Before you write code

- Open an issue first for anything bigger than a small fix, so that nobody works twice.
- The parts talk to each other only through the types in `Modules/HandsCore`. Read those first, then [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

## Rules

1. Your own work only. Say where an idea, a picture or a list comes from.
2. No third-party packages. The frameworks of macOS are enough so far.
3. Tests never touch the real computer: no clicks, no typing, no microphone, no sound, no permission box. Put a small protocol around the system call and test with a fake.
4. Never log words, typed text, names of buttons, window titles or pictures. `Trace` takes names and numbers.
5. Whatever waits must end within 20 ms when it is cancelled. Stop has to feel instant.
6. The safety gate only gets stricter without a talk in an issue. A new risky action needs a test, and everyday actions must stay free of questions.
7. Small, readable code. A comment gives a reason that the code cannot show.
8. Text for people is short, calm and simple, and says what to do next.

## Tests

```bash
./scripts/test_all.sh
```

One module:

```bash
./scripts/t.sh HandsRules
```

On Windows, the shell first and then a module. The second line is for the modules whose tests speak of Mac apps and keys: Core, Brain, Rules, Loop and Sim.

```powershell
powershell -ExecutionPolicy Bypass -File Windows\build.ps1 -Test
$env:HANDS_TEST_OS = 'mac'
swift test --package-path Modules\HandsLoop --experimental-maximum-parallelization-width 24
```

The practice tasks run on a pretend Mac, so nothing on yours is clicked. See [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md#practice-tasks).
