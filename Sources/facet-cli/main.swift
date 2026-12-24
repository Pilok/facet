import AppKit
import Foundation
import FacetCore
import FacetHardware

let profile = DeviceProfile.opalC1
/// The app's, so that a check from the terminal leaves the flicker filter as chosen in the menu.
let preferences = Preferences(defaults: UserDefaults(suiteName: "io.github.pilok.facet") ?? .standard)

func usage() -> Never {
    print("""
    usage: facet-cli read
           facet-cli set <control>=<raw> ...
           facet-cli apply-seed
           facet-cli watch
           facet-cli refocus [settle-ms]
    controls: \(profile.controls.map(\.id.rawValue).joined(separator: ", "))
    """)
    exit(64)
}

func openDevice() -> IOKitUVCDevice {
    do { return try IOKitUVCDevice.open(profile: profile) } catch {
        print("error: \(profile.name) not found (\(error))")
        exit(1)
    }
}

func describe(_ error: Error) -> String {
    if case UVCError.requestFailed(let kr) = error { return "refused (0x\(String(UInt32(bitPattern: kr), radix: 16)))" }
    return "\(error)"
}

let args = Array(CommandLine.arguments.dropFirst())
switch args.first {
case "read":
    let device = openDevice()
    for spec in profile.controls {
        let value = (try? device.read(spec)).map(String.init) ?? "-"
        print("\(spec.id.rawValue.padding(toLength: 17, withPad: " ", startingAt: 0)) \(value)  [\(spec.range.lowerBound)...\(spec.range.upperBound)]")
    }
case "set":
    let device = openDevice()
    for pair in args.dropFirst() {
        let parts = pair.split(separator: "=", maxSplits: 1).map(String.init)
        guard parts.count == 2, let id = ControlID(rawValue: parts[0]), let spec = profile.spec(id), let raw = Int(parts[1]) else {
            print("\(pair): unknown control or value"); continue
        }
        let value = Conversions.clamp(raw, to: spec)
        do {
            try device.write(spec, value: value)
            print("\(id.rawValue) <- \(value): now \((try? device.read(spec)).map(String.init) ?? "-")")
        } catch {
            print("\(id.rawValue) <- \(value): \(describe(error))")
        }
    }
case "apply-seed":
    let device = openDevice()
    let seed = PresetLibrary.seeded(profile: profile, name: "Seed").presets[0]
    let start = Date()
    let outcome = ApplyEngine.apply(seed, powerLine: preferences.powerLine, profile: profile, to: device)
    print("\(outcome) in \(Int(Date().timeIntervalSince(start) * 1000)) ms")
case "watch":
    // On each arrival: time until the camera answers, then apply the seed preset.
    @MainActor func probeArrival() {
        let start = Date()
        let focus = profile.spec(.focus)!
        while Date().timeIntervalSince(start) < 5 {
            if let device = try? IOKitUVCDevice.open(profile: profile), (try? device.read(focus)) != nil {
                let ready = Int(Date().timeIntervalSince(start) * 1000)
                let seed = PresetLibrary.seeded(profile: profile, name: "Seed").presets[0]
                let outcome = ApplyEngine.apply(seed, powerLine: preferences.powerLine, profile: profile, to: device)
                print("  ready after \(ready) ms, apply-seed: \(outcome) (\(Int(Date().timeIntervalSince(start) * 1000)) ms total)")
                fflush(stdout)
                return
            }
            Thread.sleep(forTimeInterval: 0.05)
        }
        print("  camera did not answer within 5 s"); fflush(stdout)
    }
    MainActor.assumeIsolated {
        let monitor = DeviceMonitor(profile: profile) { connected in
            let stamp = ISO8601DateFormatter().string(from: Date())
            print("\(stamp) \(connected ? "connected" : "disconnected")")
            fflush(stdout)
            if connected { probeArrival() }
        }
        monitor.start()
        print("watching \(profile.name), Ctrl-C to stop"); fflush(stdout)
        withExtendedLifetime(monitor) { RunLoop.main.run() }
    }
case "refocus":
    let device = openDevice()
    let settle = args.count > 1 ? Int(args[1]) ?? 60 : 60
    let refocuser = Refocuser(device: device, profile: profile, grabber: FrameGrabber(modelID: profile.modelID), settle: .milliseconds(settle))
    let start = Date()
    let done = DispatchSemaphore(value: 0)
    // Detached: top-level code runs on the main actor, which `done.wait()` blocks.
    Task.detached {
        do {
            let value = try await refocuser.run()
            print("focus \(value) in \(Int(Date().timeIntervalSince(start) * 1000)) ms (settle \(settle) ms)")
        } catch {
            print("refocus failed: \(error) after \(Int(Date().timeIntervalSince(start) * 1000)) ms")
        }
        done.signal()
    }
    done.wait()
default:
    usage()
}
