import Foundation
import HandsCore
import HandsWire

// The core of HandsFlight for Windows. The shell starts it and talks to it over standard input and output; see docs/WIRE.md.
let (read, write) = StandardPipes.take()
FineTimer.start()
// It also runs on a Mac, for the tests. The shell is one for Windows there too.
exit(await OS.$here.withValue(.windows) { await CoreProgram(wire: Wire(read: read, write: write)).run() })
