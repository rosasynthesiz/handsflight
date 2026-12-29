#!/bin/zsh
# Builds and tests one module: scripts/t.sh HandsMap [extra swift test options]
# WIDTH=4 lets only four tests of a module run at once, for a slow or shared computer.
set -e
cd "${0:A:h}/../Modules/$1"; shift
[[ -z ${WIDTH:-} ]] || set -- --experimental-maximum-parallelization-width $WIDTH "$@"
D=/Library/Developer/CommandLineTools/Library/Developer
# Without Xcode, Swift has to be told where the Testing library is.
[[ $(xcode-select -p) == /Library/Developer/CommandLineTools ]] || exec swift test "$@"
exec swift test -Xswiftc -F$D/Frameworks -Xlinker -F$D/Frameworks -Xlinker -rpath -Xlinker $D/Frameworks -Xlinker -rpath -Xlinker $D/usr/lib "$@"
