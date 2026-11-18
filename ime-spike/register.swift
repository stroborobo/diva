// Makes the installed input method known to macOS without a logout.
// Enabling it stays a step in System Settings.
import Carbon
import Foundation

let url = URL(fileURLWithPath: CommandLine.arguments[1]) as CFURL
let status = TISRegisterInputSource(url)
guard status == noErr else {
    FileHandle.standardError.write("TISRegisterInputSource failed: \(status)\n".data(using: .utf8)!)
    exit(1)
}
print("registered \(CommandLine.arguments[1])")
