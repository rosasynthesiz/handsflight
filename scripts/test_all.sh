#!/bin/zsh
# Tests every module, four at a time, or as many as JOBS says. Nothing is clicked, typed, heard or sent.
# Many tests measure milliseconds. On a slow, shared computer TRIES=3 runs a module again, and says so,
# and ROOM=3 gives the tests that measure milliseconds three times as long.
cd "${0:A:h}/.."
logs=$(mktemp -d); typeset -i n=0
# The practice tasks have no tests of their own: they are played.
run() { if [[ -d Modules/$1/Tests ]]; then ./scripts/t.sh $1; else swift run --package-path Modules/$1 -c release hands-tasks --parallel 8; fi }
one() {
  local name=${1:t} try
  for try in {1..${TRIES:-1}}; do
    run $1 >$logs/$name.log 2>&1 && { print "ok      $name$( (( try > 1 )) && print " (try $try)" )"; return }
    print "FAILED  $name"; grep -E "error:|✘" $logs/$name.log | sort -u | head -20
  done
  touch $logs/failed
}
for m in Modules/*(/) App; do
  [[ $m == App ]] && m=../App || m=${m:t}
  one $m &
  (( ++n % ${JOBS:-4} )) || wait
done
wait
[[ ! -e $logs/failed ]] && rm -r $logs || { print "Logs: $logs"; exit 1 }
