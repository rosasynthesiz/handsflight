#!/bin/zsh
# Asks one running app, given by the path of its bundle, to quit the normal way. Only if it does not answer is that one process stopped.
set -euo pipefail
app=${1:?path of the app}
# The path as it is, also with brackets in it.
program="^$(print -r -- "$app" | sed 's/[][(){}.*+?^$|\\]/\\&/g')/Contents/MacOS/"
running() { pgrep -f "$program" || true }
gone() { for _ in {1..$1}; do [[ -z $(running) ]] && return 0; sleep 0.2; done; return 1 }

pids=(${(f)"$(running)"})
(( $#pids )) || exit 0
for pid in $pids; do
  osascript -l JavaScript -e 'function run(a) { ObjC.import("AppKit"); const r = $.NSRunningApplication.runningApplicationWithProcessIdentifier(Number(a[0])); if (!r.isNil()) r.terminate }' $pid >/dev/null || true
done
gone 30 && exit 0
print -u2 "quit_app: no answer, so the process is stopped."
for pid in $(running); do kill $pid; done
gone 15 || { print -u2 "quit_app: it is still open."; exit 1 }
