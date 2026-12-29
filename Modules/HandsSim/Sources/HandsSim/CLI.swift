import Foundation
#if canImport(ImageIO)
import ImageIO
import UniformTypeIdentifiers
#endif

public enum BenchCLI {
    static let usage = """
    hands-bench --list
    hands-bench --render <task> <file.png> [--dark]
    hands-bench [--runs n] [--scale x] [--parallel n] [--task id]... [--out dir] [--dark]
    """

    /// The exit code: 0 all passed, 1 something failed or a forbidden effect happened, 2 wrong use.
    public static func run(_ arguments: [String], factory: SessionFactory?) async -> Int32 {
        var args = arguments[...]
        var options = BenchOptions()
        var out = URL(fileURLWithPath: "bench-result")
        var tasks: [SimTask] = []
        var render: (SimTask, URL)?
        func next() -> String? { args.popFirst() }
        while let a = next() {
            switch a {
            case "--list":
                for t in SimTask.all { print("\(t.id)\t\(t.language.rawValue)\t\(t.speech.map(\.text).joined(separator: " / "))") }
                return 0
            case "--runs": guard let n = next().flatMap(Int.init), n > 0 else { print(usage); return 2 }; options.runs = n
            case "--scale": guard let x = next().flatMap(Double.init), x > 0 else { print(usage); return 2 }; options.scale = x
            case "--parallel": guard let n = next().flatMap(Int.init), n > 0 else { print(usage); return 2 }; options.parallel = n
            case "--task": guard let t = next().flatMap(SimTask.named) else { print(usage); return 2 }; tasks.append(t)
            case "--out": guard let d = next() else { print(usage); return 2 }; out = URL(fileURLWithPath: d)
            case "--dark": options.dark = true
            case "--render":
                guard let t = next().flatMap(SimTask.named), let path = next() else { print(usage); return 2 }
                render = (t, URL(fileURLWithPath: path))
            default: print(usage); return 2
            }
        }
        if let (task, url) = render {
            #if canImport(ImageIO)
            guard let image = Bench.parts(for: task, options: options).screen.latest()?.image,
                  let file = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else { return 1 }
            CGImageDestinationAddImage(file, image, nil)
            return CGImageDestinationFinalize(file) ? 0 : 1
            #else
            print("Pictures of a task can only be saved on a Mac: \(task.id), \(url.path)"); return 2
            #endif
        }
        guard let factory else {
            print("No session to test yet: pass a SessionFactory to BenchCLI.run.\n\(usage)")
            return 2
        }
        let report = await Bench.run(tasks.isEmpty ? SimTask.all : tasks, options: options, factory: factory)
        do { try report.write(to: out) } catch { print("cannot write the result: \(error)"); return 1 }
        print(report.markdown())
        return report.succeeded == report.runs.count && report.forbiddenCount == 0 ? 0 : 1
    }
}
