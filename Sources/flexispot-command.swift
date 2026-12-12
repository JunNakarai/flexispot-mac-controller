import Darwin
import Foundation

enum FlexiSpotCommand: String, CaseIterable {
    case wakeUp = "wake"
    case up = "up"
    case down = "down"
    case preset1 = "preset1"
    case preset2 = "preset2"
    case sitting = "sit"
    case standing = "stand"

    var frame: [UInt8] {
        switch self {
        case .wakeUp:
            return [0x9b, 0x06, 0x02, 0x00, 0x00, 0x6c, 0xa1, 0x9d]
        case .up:
            return [0x9b, 0x06, 0x02, 0x01, 0x00, 0xfc, 0xa0, 0x9d]
        case .down:
            return [0x9b, 0x06, 0x02, 0x02, 0x00, 0x0c, 0xa0, 0x9d]
        case .preset1:
            return [0x9b, 0x06, 0x02, 0x04, 0x00, 0xac, 0xa3, 0x9d]
        case .preset2:
            return [0x9b, 0x06, 0x02, 0x08, 0x00, 0xac, 0xa6, 0x9d]
        case .sitting:
            return [0x9b, 0x06, 0x02, 0x00, 0x01, 0xac, 0x60, 0x9d]
        case .standing:
            return [0x9b, 0x06, 0x02, 0x10, 0x00, 0xac, 0xac, 0x9d]
        }
    }

    var interruptCommand: FlexiSpotCommand? {
        switch self {
        case .sitting:
            return .up
        case .standing:
            return .down
        case .preset1, .preset2:
            return .wakeUp
        case .wakeUp, .up, .down:
            return nil
        }
    }
}

struct Options {
    enum AdjustmentMode {
        case normal, noWake, holdPulse
    }

    var command: FlexiSpotCommand?
    var port: String?
    var savePort: String?
    var adjustmentMode: AdjustmentMode = .normal
    var shouldListPorts = false
    var shouldPrintHelp = false
}

let configDirectory = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent(".flexispot-web-controller", isDirectory: true)
let configFile = configDirectory.appendingPathComponent("port")
let launcherStateFile = configDirectory.appendingPathComponent("launcher-state.json")
let stopWindowSeconds: TimeInterval = 30

do {
    let options = try parseOptions(CommandLine.arguments.dropFirst())

    if options.shouldPrintHelp {
        printUsage()
        exit(EXIT_SUCCESS)
    }

    if options.shouldListPorts {
        listSerialPorts()
        exit(EXIT_SUCCESS)
    }

    if let savePort = options.savePort {
        try saveSerialPort(savePort)
        print("Saved serial port: \(savePort)")
        exit(EXIT_SUCCESS)
    }

    let command = try options.command ?? inferCommandFromExecutableName()
    guard let command else {
        throw CLIError.message("Command is required.")
    }

    if options.adjustmentMode != .normal && command != .up && command != .down {
        throw CLIError.message("--no-wake and --hold-pulse require up or down.")
    }

    let portPath = try options.port ?? loadSavedPort()
    if let interruptCommand = command.interruptCommand, shouldInterrupt(command) {
        try send(command: interruptCommand, to: portPath, mode: .noWake)
        try clearLauncherState()
        print("interrupt")
        log("Sent interrupt-stop \(interruptCommand.rawValue) for \(command.rawValue) to \(portPath).")
    } else {
        try send(command: command, to: portPath, mode: options.adjustmentMode)
        try saveLauncherState(command)
        log("Sent \(command.rawValue) to \(portPath).")
    }
} catch {
    log("Error: \(error.localizedDescription)")
    fputs("flexispot-command: \(error.localizedDescription)\n", stderr)
    fputs("Run with --help for usage.\n", stderr)
    exit(EXIT_FAILURE)
}

func parseOptions(_ arguments: ArraySlice<String>) throws -> Options {
    var options = Options()
    var iterator = arguments.makeIterator()

    while let argument = iterator.next() {
        switch argument {
        case "--help", "-h":
            options.shouldPrintHelp = true
        case "--list-ports":
            options.shouldListPorts = true
        case "--hold-pulse", "--no-wake":
            guard options.adjustmentMode == .normal else {
                throw CLIError.message("Specify only one of --no-wake or --hold-pulse.")
            }
            options.adjustmentMode = argument == "--hold-pulse" ? .holdPulse : .noWake
        case "--port":
            guard let value = iterator.next() else {
                throw CLIError.message("--port requires a path.")
            }
            options.port = value
        case "--save-port":
            guard let value = iterator.next() else {
                throw CLIError.message("--save-port requires a path.")
            }
            options.savePort = value
        default:
            guard options.command == nil else {
                throw CLIError.message("Unexpected argument: \(argument)")
            }
            guard let command = FlexiSpotCommand(rawValue: argument.lowercased()) else {
                throw CLIError.message("Unknown command: \(argument)")
            }
            options.command = command
        }
    }

    return options
}

func printUsage() {
    print("""
    Usage:
      flexispot-command --list-ports
      flexispot-command --save-port /dev/cu.usbserial-XXXX
      flexispot-command [--port /dev/cu.usbserial-XXXX] [--no-wake|--hold-pulse] up|down
      flexispot-command [--port /dev/cu.usbserial-XXXX] preset1|preset2|sit|stand|wake

    --no-wake sends one adjustment without waking the desk.
    --hold-pulse sends six adjustments 20 ms apart without waking the desk.
    The Dock launcher apps infer their command from the app name and use the port saved by --save-port.
    Repeating a position within 30 seconds sends an interrupt and prints "interrupt".
    """)
}

func inferCommandFromExecutableName() throws -> FlexiSpotCommand? {
    let executableName = URL(fileURLWithPath: CommandLine.arguments[0])
        .deletingPathExtension()
        .lastPathComponent
        .lowercased()

    if executableName.contains("preset 1") || executableName.contains("preset1") {
        return .preset1
    }

    if executableName.contains("preset 2") || executableName.contains("preset2") {
        return .preset2
    }

    if executableName.contains("sit") {
        return .sitting
    }

    if executableName.contains("stand") {
        return .standing
    }

    if executableName.contains("wake") {
        return .wakeUp
    }

    return nil
}

func listSerialPorts() {
    let deviceDirectory = URL(fileURLWithPath: "/dev", isDirectory: true)
    let names = (try? FileManager.default.contentsOfDirectory(
        at: deviceDirectory,
        includingPropertiesForKeys: nil
    )) ?? []

    let ports = names
        .map(\.lastPathComponent)
        .filter { $0.hasPrefix("cu.") }
        .sorted()

    if ports.isEmpty {
        print("No /dev/cu.* serial ports found.")
        return
    }

    for port in ports {
        print("/dev/\(port)")
    }
}

func saveSerialPort(_ portPath: String) throws {
    try FileManager.default.createDirectory(
        at: configDirectory,
        withIntermediateDirectories: true
    )
    try "\(portPath)\n".write(to: configFile, atomically: true, encoding: .utf8)
}

func loadSavedPort() throws -> String {
    guard FileManager.default.fileExists(atPath: configFile.path) else {
        throw CLIError.message("No saved serial port. Run --list-ports, then --save-port /dev/cu....")
    }

    let value = try String(contentsOf: configFile, encoding: .utf8)
        .trimmingCharacters(in: .whitespacesAndNewlines)
    guard !value.isEmpty else {
        throw CLIError.message("Saved serial port is empty. Run --save-port /dev/cu....")
    }
    return value
}

func send(command: FlexiSpotCommand, to portPath: String, mode: Options.AdjustmentMode) throws {
    let descriptor = open(portPath, O_RDWR | O_NOCTTY | O_NONBLOCK)
    guard descriptor >= 0 else {
        throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }
    defer {
        close(descriptor)
    }

    var flags = fcntl(descriptor, F_GETFL)
    if flags >= 0 {
        flags &= ~O_NONBLOCK
        _ = fcntl(descriptor, F_SETFL, flags)
    }

    try configureSerialPort(descriptor)
    if mode == .normal && command != .wakeUp {
        try writeFrame(FlexiSpotCommand.wakeUp.frame, to: descriptor)
        usleep(250_000)
    }

    try writeFrame(command.frame, to: descriptor)
    if mode == .holdPulse {
        // Bound each request so losing the browser cannot leave movement running.
        for _ in 0..<5 {
            usleep(20_000)
            try writeFrame(command.frame, to: descriptor)
        }
    }

    guard tcdrain(descriptor) == 0 else {
        throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }
}

func shouldInterrupt(_ command: FlexiSpotCommand) -> Bool {
    guard
        let state = try? loadLauncherState(),
        state.command == command.rawValue,
        Date().timeIntervalSince1970 - state.timestamp <= stopWindowSeconds
    else {
        return false
    }

    return true
}

func saveLauncherState(_ command: FlexiSpotCommand) throws {
    guard command.interruptCommand != nil else {
        try clearLauncherState()
        return
    }

    try FileManager.default.createDirectory(
        at: configDirectory,
        withIntermediateDirectories: true
    )

    let state = LauncherState(command: command.rawValue, timestamp: Date().timeIntervalSince1970)
    let data = try JSONEncoder().encode(state)
    try data.write(to: launcherStateFile, options: .atomic)
}

func loadLauncherState() throws -> LauncherState {
    let data = try Data(contentsOf: launcherStateFile)
    return try JSONDecoder().decode(LauncherState.self, from: data)
}

func clearLauncherState() throws {
    guard FileManager.default.fileExists(atPath: launcherStateFile.path) else {
        return
    }

    try FileManager.default.removeItem(at: launcherStateFile)
}

func configureSerialPort(_ descriptor: Int32) throws {
    var options = termios()
    guard tcgetattr(descriptor, &options) == 0 else {
        throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }

    cfmakeraw(&options)
    guard cfsetspeed(&options, speed_t(B9600)) == 0 else {
        throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EINVAL)
    }

    options.c_cflag |= tcflag_t(CLOCAL | CREAD)
    options.c_cflag &= ~tcflag_t(CSIZE | PARENB | CSTOPB)
    options.c_cflag |= tcflag_t(CS8)
    options.c_iflag &= ~tcflag_t(IXON | IXOFF | IXANY)

    guard tcsetattr(descriptor, TCSANOW, &options) == 0 else {
        throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }
}

func writeFrame(_ frame: [UInt8], to descriptor: Int32) throws {
    let written = frame.withUnsafeBytes { buffer in
        write(descriptor, buffer.baseAddress, frame.count)
    }

    guard written == frame.count else {
        throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }
}

func log(_ message: String) {
    let timestamp = ISO8601DateFormatter().string(from: Date())
    let line = "[\(timestamp)] \(message)\n"

    do {
        try FileManager.default.createDirectory(
            at: configDirectory,
            withIntermediateDirectories: true
        )

        if FileManager.default.fileExists(atPath: configFile.deletingLastPathComponent().path) {
            let logFile = configDirectory.appendingPathComponent("launcher.log")
            if FileManager.default.fileExists(atPath: logFile.path) {
                let handle = try FileHandle(forWritingTo: logFile)
                try handle.seekToEnd()
                try handle.write(contentsOf: Data(line.utf8))
                try handle.close()
            } else {
                try line.write(to: logFile, atomically: true, encoding: .utf8)
            }
        }
    } catch {
        // Logging must not block desk commands.
    }
}

enum CLIError: LocalizedError {
    case message(String)

    var errorDescription: String? {
        switch self {
        case .message(let message):
            return message
        }
    }
}

struct LauncherState: Codable {
    let command: String
    let timestamp: TimeInterval
}
