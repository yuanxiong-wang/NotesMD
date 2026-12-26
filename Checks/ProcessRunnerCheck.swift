import Foundation

@main
enum ProcessRunnerCheck {
    static func main() {
        func expect(_ ok: Bool, _ message: String) {
            if !ok {
                print("FAIL \(message)")
                exit(1)
            }
        }

        expect(
            ProcessRunner.stripSingleTrailingNewline("note body\n") == "note body",
            "osascript trailing newline should be removed"
        )
        expect(
            ProcessRunner.stripSingleTrailingNewline("  keep spaces  \n") == "  keep spaces  ",
            "Leading or trailing spaces in note text were trimmed"
        )
        expect(
            ProcessRunner.stripSingleTrailingNewline("line\n\n") == "line\n",
            "Only one trailing newline should be removed"
        )

        do {
            let output = try ProcessRunner.run(
                "/usr/bin/perl",
                arguments: ["-e", "print 'x' x 200000"],
                timeout: 5
            )
            expect(output.count == 200_000, "Large stdout was truncated or deadlocked, got \(output.count)")
        } catch {
            expect(false, "Large stdout command failed: \(error)")
        }

        do {
            _ = try ProcessRunner.run("/bin/sleep", arguments: ["5"], timeout: 0.3)
            expect(false, "Timeout should have fired")
        } catch is ProcessRunner.TimeoutError {
            print("ok   timeout")
        } catch {
            expect(false, "Unexpected timeout error: \(error)")
        }

        print("All process runner checks passed.")
    }
}
