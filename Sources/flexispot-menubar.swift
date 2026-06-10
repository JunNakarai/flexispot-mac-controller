import AppKit
import Darwin
import Foundation

enum DeskCommand: String {
    case wake = "wake"
    case up = "up"
    case down = "down"
    case preset1 = "preset1"
    case preset2 = "preset2"
    case sit = "sit"
    case stand = "stand"

    var label: String {
        switch self {
        case .wake:
            return "Wake"
        case .up:
            return "Stop / Nudge Up"
        case .down:
            return "Stop / Nudge Down"
        case .preset1:
            return "Preset 1"
        case .preset2:
            return "Preset 2"
        case .sit:
            return "Sit"
        case .stand:
            return "Stand"
        }
    }

    var frame: [UInt8] {
        switch self {
        case .wake:
            return [0x9b, 0x06, 0x02, 0x00, 0x00, 0x6c, 0xa1, 0x9d]
        case .up:
            return [0x9b, 0x06, 0x02, 0x01, 0x00, 0xfc, 0xa0, 0x9d]
        case .down:
            return [0x9b, 0x06, 0x02, 0x02, 0x00, 0x0c, 0xa0, 0x9d]
        case .preset1:
            return [0x9b, 0x06, 0x02, 0x04, 0x00, 0xac, 0xa3, 0x9d]
        case .preset2:
            return [0x9b, 0x06, 0x02, 0x08, 0x00, 0xac, 0xa6, 0x9d]
        case .sit:
            return [0x9b, 0x06, 0x02, 0x00, 0x01, 0xac, 0x60, 0x9d]
        case .stand:
            return [0x9b, 0x06, 0x02, 0x10, 0x00, 0xac, 0xac, 0x9d]
        }
    }
}

let configDirectory = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent(".flexispot-web-controller", isDirectory: true)
let portFile = configDirectory.appendingPathComponent("port")
let logFile = configDirectory.appendingPathComponent("menubar.log")
let heightLogFile = configDirectory.appendingPathComponent("height-log.csv")

final class SerialDeskConnection {
    private var descriptor: Int32 = -1
    private(set) var portPath: String?
    private var readBuffer: [UInt8] = []

    var isConnected: Bool {
        descriptor >= 0
    }

    func connect() throws {
        if isConnected {
            return
        }

        let path = try loadSavedPort()
        let opened = open(path, O_RDWR | O_NOCTTY | O_NONBLOCK)
        guard opened >= 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }

        descriptor = opened
        portPath = path

        do {
            try configureSerialPort()
            try send(.wake, wakeFirst: false)
        } catch {
            disconnect()
            throw error
        }
    }

    func reconnect() throws {
        disconnect()
        try connect()
    }

    func disconnect() {
        if descriptor >= 0 {
            close(descriptor)
        }

        descriptor = -1
        portPath = nil
        readBuffer = []
    }

    func send(_ command: DeskCommand, wakeFirst: Bool = true) throws {
        try connect()

        if wakeFirst {
            try writeFrame(DeskCommand.wake.frame)
            usleep(250_000)
        }

        if command != .wake || !wakeFirst {
            try writeFrame(command.frame)
        }

        tcdrain(descriptor)
    }

    func readHeightSamples() throws -> [Double] {
        try connect()

        var samples: [Double] = []
        var chunk = [UInt8](repeating: 0, count: 256)

        while true {
            let count = chunk.withUnsafeMutableBytes { buffer in
                read(descriptor, buffer.baseAddress, buffer.count)
            }
            if count > 0 {
                readBuffer.append(contentsOf: chunk.prefix(count))
                let result = extractHeightSamples(from: readBuffer)
                readBuffer = result.remainder
                samples.append(contentsOf: result.samples)
                continue
            }

            if count == 0 || errno == EAGAIN || errno == EWOULDBLOCK {
                break
            }

            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }

        return samples
    }

    private func loadSavedPort() throws -> String {
        guard FileManager.default.fileExists(atPath: portFile.path) else {
            throw AppError.message("No saved serial port. Run flexispot-command --save-port first.")
        }

        let path = try String(contentsOf: portFile, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !path.isEmpty else {
            throw AppError.message("Saved serial port is empty.")
        }

        return path
    }

    private func configureSerialPort() throws {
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

    private func writeFrame(_ frame: [UInt8]) throws {
        let written = frame.withUnsafeBytes { buffer in
            write(descriptor, buffer.baseAddress, frame.count)
        }

        guard written == frame.count else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }
}

final class FlexiSpotMenuBarApp: NSObject, NSApplicationDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let connection = SerialDeskConnection()
    private let menu = NSMenu()
    private let statusMenuItem = NSMenuItem(title: "Disconnected", action: nil, keyEquivalent: "")
    private let heightMenuItem = NSMenuItem(title: "Height: --", action: nil, keyEquivalent: "")
    private let loggingMenuItem = NSMenuItem(title: "Logging: waiting for height", action: nil, keyEquivalent: "")
    private var readTimer: Timer?
    private var heightLogTimer: Timer?
    private var wakeTimer: Timer?
    private var latestHeightCm: Double?
    private var latestHeightAt: Date?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        configureStatusItem()
        rebuildMenu()
        connectOnLaunch()
        startBackgroundLogging()
    }

    func applicationWillTerminate(_ notification: Notification) {
        readTimer?.invalidate()
        heightLogTimer?.invalidate()
        wakeTimer?.invalidate()
        connection.disconnect()
    }

    private func configureStatusItem() {
        statusItem.button?.title = "Desk"
        statusItem.button?.toolTip = "FlexiSpot"
        statusItem.menu = menu
    }

    private func rebuildMenu() {
        menu.removeAllItems()
        menu.addItem(statusMenuItem)
        menu.addItem(heightMenuItem)
        menu.addItem(loggingMenuItem)
        menu.addItem(NSMenuItem.separator())
        menu.addItem(commandItem(.sit, key: "s"))
        menu.addItem(commandItem(.stand, key: "t"))
        menu.addItem(commandItem(.preset1, key: "1"))
        menu.addItem(commandItem(.preset2, key: "2"))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(commandItem(.up, key: "u"))
        menu.addItem(commandItem(.down, key: "d"))
        menu.addItem(commandItem(.wake, key: "w"))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "Reconnect", action: #selector(reconnect), keyEquivalent: "r"))
        menu.addItem(NSMenuItem(title: "Open Log", action: #selector(openLog), keyEquivalent: "l"))
        menu.addItem(NSMenuItem(title: "Open Height Log", action: #selector(openHeightLog), keyEquivalent: "h"))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "Quit FlexiSpot", action: #selector(quit), keyEquivalent: "q"))

        for item in menu.items where item.action != nil {
            item.target = self
        }
    }

    private func commandItem(_ command: DeskCommand, key: String) -> NSMenuItem {
        let item = NSMenuItem(title: command.label, action: #selector(sendCommand(_:)), keyEquivalent: key)
        item.representedObject = command.rawValue
        return item
    }

    private func connectOnLaunch() {
        do {
            try connection.connect()
            updateStatus("Connected: \(connection.portPath ?? "serial")")
            log("Connected to \(connection.portPath ?? "serial").")
        } catch {
            updateStatus("Disconnected: \(error.localizedDescription)")
            log("Connection error: \(error.localizedDescription)")
        }
    }

    private func updateStatus(_ message: String) {
        statusMenuItem.title = message
        statusItem.button?.title = connection.isConnected ? "Desk" : "Desk!"
    }

    private func startBackgroundLogging() {
        readTimer?.invalidate()
        heightLogTimer?.invalidate()
        wakeTimer?.invalidate()

        do {
            try appendHeightLogHeaderIfNeeded()
            loggingMenuItem.title = "Logging: waiting for height"
        } catch {
            loggingMenuItem.title = "Logging setup error"
            log("Height log setup error: \(error.localizedDescription)")
        }

        readTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            self?.readAvailableHeightSamples()
        }

        heightLogTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            self?.appendPeriodicHeightLog()
        }

        wakeTimer = Timer.scheduledTimer(withTimeInterval: 2.5, repeats: true) { [weak self] _ in
            self?.sendWakeForLogging()
        }
    }

    private func readAvailableHeightSamples() {
        do {
            let samples = try connection.readHeightSamples()
            guard let latest = samples.last else {
                return
            }

            latestHeightCm = latest
            latestHeightAt = Date()
            heightMenuItem.title = String(format: "Height: %.1f cm", latest)
            log(String(format: "Received height %.1f cm.", latest))
        } catch {
            updateStatus("Read error: \(error.localizedDescription)")
            log("Read error: \(error.localizedDescription)")
        }
    }

    private func appendPeriodicHeightLog() {
        guard let height = latestHeightCm, let sampledAt = latestHeightAt else {
            loggingMenuItem.title = "Logging: waiting for height"
            return
        }

        do {
            try appendHeightLog(heightCm: height, sampledAt: sampledAt)
            loggingMenuItem.title = String(format: "Logging: %.1f cm saved", height)
            log(String(format: "Saved height %.1f cm.", height))
        } catch {
            loggingMenuItem.title = "Logging error"
            log("Height log error: \(error.localizedDescription)")
        }
    }

    private func sendWakeForLogging() {
        do {
            try connection.send(.wake, wakeFirst: false)
        } catch {
            updateStatus("Wake error: \(error.localizedDescription)")
            log("Wake error: \(error.localizedDescription)")
        }
    }

    @objc private func sendCommand(_ sender: NSMenuItem) {
        guard
            let rawValue = sender.representedObject as? String,
            let command = DeskCommand(rawValue: rawValue)
        else {
            return
        }

        do {
            try connection.send(command)
            updateStatus("Sent \(command.label)")
            log("Sent \(command.rawValue) to \(connection.portPath ?? "serial").")
        } catch {
            updateStatus("Error: \(error.localizedDescription)")
            log("Command error: \(error.localizedDescription)")
        }
    }

    @objc private func reconnect() {
        do {
            try connection.reconnect()
            updateStatus("Connected: \(connection.portPath ?? "serial")")
            log("Reconnected to \(connection.portPath ?? "serial").")
        } catch {
            updateStatus("Reconnect failed: \(error.localizedDescription)")
            log("Reconnect error: \(error.localizedDescription)")
        }
    }

    @objc private func openLog() {
        NSWorkspace.shared.open(logFile)
    }

    @objc private func openHeightLog() {
        if !FileManager.default.fileExists(atPath: heightLogFile.path) {
            try? appendHeightLogHeaderIfNeeded()
        }

        NSWorkspace.shared.open(heightLogFile)
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}

func appendHeightLog(heightCm: Double, sampledAt: Date) throws {
    try FileManager.default.createDirectory(at: configDirectory, withIntermediateDirectories: true)
    try appendHeightLogHeaderIfNeeded()

    let loggedAt = ISO8601DateFormatter().string(from: Date())
    let sampleTime = ISO8601DateFormatter().string(from: sampledAt)
    let line = String(format: "%@,%@,%.1f\n", loggedAt, sampleTime, heightCm)
    try append(line, to: heightLogFile)
}

func appendHeightLogHeaderIfNeeded() throws {
    if FileManager.default.fileExists(atPath: heightLogFile.path) {
        return
    }

    try "logged_at,sampled_at,height_cm\n".write(to: heightLogFile, atomically: true, encoding: .utf8)
}

func append(_ line: String, to file: URL) throws {
    if FileManager.default.fileExists(atPath: file.path) {
        let handle = try FileHandle(forWritingTo: file)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(line.utf8))
        try handle.close()
    } else {
        try line.write(to: file, atomically: true, encoding: .utf8)
    }
}

func extractHeightSamples(from buffer: [UInt8]) -> (samples: [Double], remainder: [UInt8]) {
    var samples: [Double] = []
    var offset = 0

    while offset < buffer.count {
        let byte = buffer[offset]

        if byte == 0x9b {
            if offset <= buffer.count - 9 {
                let packet = Array(buffer[offset..<(offset + 9)])
                if let sample = decodeSegmentHeightPacket(packet) {
                    samples.append(sample)
                    offset += 9
                    continue
                }
            }

            if offset > buffer.count - 8 {
                break
            }

            let packet = Array(buffer[offset..<(offset + 8)])
            if let sample = decodeLegacyPacket(packet) {
                samples.append(sample)
            }

            offset += 8
            continue
        }

        if byte == 0x5a {
            if offset > buffer.count - 6 {
                break
            }

            let packet = Array(buffer[offset..<(offset + 6)])
            if let sample = decodeSevenSegmentPacket(packet) {
                samples.append(sample)
            }

            offset += 6
            continue
        }

        if byte == 0x50 {
            if offset > buffer.count - 6 {
                break
            }

            offset += 6
            continue
        }

        offset += 1
    }

    return (samples, Array(buffer[offset...]))
}

func decodeLegacyPacket(_ packet: [UInt8]) -> Double? {
    guard packet.count == 8, packet[0] == 0x9b, packet[1] == 0x06 else {
        return nil
    }

    let raw = (UInt16(packet[4]) << 8) | UInt16(packet[5])
    guard raw != 0 else {
        return nil
    }

    let height = Double(raw) / 10
    return height >= 55 && height <= 130 ? height : nil
}

func decodeSegmentHeightPacket(_ packet: [UInt8]) -> Double? {
    guard
        packet.count == 9,
        packet[0] == 0x9b,
        packet[1] == 0x07,
        packet[2] == 0x12,
        packet[8] == 0x9d
    else {
        return nil
    }

    return decodeSevenSegmentDigits(Array(packet[3...5]), middleHasDecimal: (packet[4] & 0x80) != 0)
}

func decodeSevenSegmentPacket(_ packet: [UInt8]) -> Double? {
    guard packet.count == 6, packet[0] == 0x5a, (packet[4] & 0x10) != 0 else {
        return nil
    }

    return decodeSevenSegmentDigits(Array(packet[1...3]), middleHasDecimal: (packet[2] & 0x80) != 0)
}

func decodeSevenSegmentDigits(_ segments: [UInt8], middleHasDecimal: Bool) -> Double? {
    let digits = segments.compactMap { sevenSegmentDigits[$0 & 0x7f] }
    guard digits.count == 3 else {
        return nil
    }

    let text = middleHasDecimal
        ? "\(digits[0])\(digits[1]).\(digits[2])"
        : digits.joined()
    guard let value = Double(text) else {
        return nil
    }

    return value >= 55 && value <= 130 ? value : nil
}

let sevenSegmentDigits: [UInt8: String] = [
    0x3f: "0",
    0x06: "1",
    0x5b: "2",
    0x4f: "3",
    0x66: "4",
    0x6d: "5",
    0x7d: "6",
    0x07: "7",
    0x7f: "8",
    0x6f: "9"
]

func log(_ message: String) {
    let timestamp = ISO8601DateFormatter().string(from: Date())
    let line = "[\(timestamp)] \(message)\n"

    do {
        try FileManager.default.createDirectory(at: configDirectory, withIntermediateDirectories: true)

        if FileManager.default.fileExists(atPath: logFile.path) {
            let handle = try FileHandle(forWritingTo: logFile)
            try handle.seekToEnd()
            try handle.write(contentsOf: Data(line.utf8))
            try handle.close()
        } else {
            try line.write(to: logFile, atomically: true, encoding: .utf8)
        }
    } catch {
        // Logging is best-effort only.
    }
}

enum AppError: LocalizedError {
    case message(String)

    var errorDescription: String? {
        switch self {
        case .message(let message):
            return message
        }
    }
}

let app = NSApplication.shared
let delegate = FlexiSpotMenuBarApp()
app.delegate = delegate
app.run()
