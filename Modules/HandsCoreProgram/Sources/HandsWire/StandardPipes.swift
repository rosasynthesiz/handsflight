import Foundation
#if os(Windows)
import WinSDK
#endif

/// Standard input and output, taken away from everybody else. A `print` anywhere in the program, also in a library, goes to standard
/// error from now on, because a single foreign byte would break the messages.
public enum StandardPipes {
    #if os(Windows)
    /// The handles of the system, so nothing turns a line feed into two bytes.
    private struct Handle: @unchecked Sendable { var h: HANDLE? }

    public static func take() -> (read: Wire.Read, write: Wire.Write) {
        func copy(_ which: DWORD) -> Handle {
            var h: HANDLE?
            _ = DuplicateHandle(GetCurrentProcess(), GetStdHandle(which), GetCurrentProcess(), &h, 0, false, DWORD(DUPLICATE_SAME_ACCESS))
            return Handle(h: h)
        }
        let input = copy(STD_INPUT_HANDLE), output = copy(STD_OUTPUT_HANDLE)
        _ = freopen("NUL", "r", stdin)
        if _dup2(2, 1) != 0 { _ = freopen("NUL", "w", stdout) }
        SetStdHandle(STD_INPUT_HANDLE, nil)
        SetStdHandle(STD_OUTPUT_HANDLE, GetStdHandle(STD_ERROR_HANDLE))
        return ({ buffer in
            while true {
                var n: DWORD = 0
                guard ReadFile(input.h, buffer.baseAddress, DWORD(min(buffer.count, 1 << 20)), &n, nil) else { return 0 }
                // Somebody wrote nothing at all, which is no end for a pipe.
                if n == 0, GetFileType(input.h) == DWORD(FILE_TYPE_PIPE) { continue }
                return Int(n)
            }
        }, { buffer in
            var at = 0
            while at < buffer.count {
                var n: DWORD = 0
                guard WriteFile(output.h, buffer.baseAddress! + at, DWORD(min(buffer.count - at, 1 << 20)), &n, nil) else { return false }
                at += Int(n)
            }
            return true
        })
    }
    #else
    public static func take() -> (read: Wire.Read, write: Wire.Write) {
        let input = dup(0), output = dup(1), null = open("/dev/null", O_RDWR)
        dup2(null, 0); dup2(2, 1)
        // The other program may be gone. That is an error of the call, no end of ours in the middle of something.
        signal(SIGPIPE, SIG_IGN)
        return ({ buffer in
            while true {
                let n = Foundation.read(input, buffer.baseAddress, buffer.count)
                if n < 0, errno == EINTR { continue }
                return n
            }
        }, { buffer in
            var at = 0
            while at < buffer.count {
                let n = Foundation.write(output, buffer.baseAddress! + at, buffer.count - at)
                if n < 0, errno == EINTR { continue }
                if n <= 0 { return false }
                at += n
            }
            return true
        })
    }
    #endif
}
