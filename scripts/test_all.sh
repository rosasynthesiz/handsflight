#!/bin/zsh
# Tests every module, four at a time, or as many as JOBS says. Nothing is clicked, typed, heard or sent.
cd "${0:A:h}/.."
logs=$(mktemp -d); typeset -i n=0
# The practice tasks have no tests of their own: they are played.
run() { if [[ -d Modules/$1/Tests ]]; then ./scripts/t.sh $1; else swift run --package-path Modules/$1 -c release hands-tasks --parallel 8; fi }
one() { run $1 >$logs/${1:t}.log 2>&1 && print "ok      ${1:t}" || { print "FAILED  ${1:t}"; touch $logs/failed; grep -E "error:|✘" $logs/${1:t}.log | sort -u | head -20 } }
for m in Modules/*(/) App; do
  [[ $m == App ]] && m=../App || m=${m:t}
  one $m &
  (( ++n % ${JOBS:-4} )) || wait
done
wait
[[ ! -e $logs/failed ]] && rm -r $logs || { print "Logs: $logs"; exit 1 }
