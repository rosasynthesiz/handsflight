import Foundation
#if os(Windows)
import WinSDK
#endif

public enum Files {
    /// Puts `fresh` in the place of `file` in one step, whether or not there was one.
    public static func replace(_ file: URL, with fresh: URL) -> Bool {
        #if os(Windows)
        fresh.path.withCString(encodedAs: UTF16.self) { from in
            file.path.withCString(encodedAs: UTF16.self) { to in MoveFileExW(from, to, DWORD(MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH)) }
        }
        #else
        rename(fresh.path, file.path) == 0
        #endif
    }
}
