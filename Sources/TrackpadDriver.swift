import AppKit
import Darwin
import IOKit

private typealias ContactCallback = @convention(c) (
    UnsafeMutableRawPointer?, UnsafeRawPointer?, Int32, Double, Int32
) -> Int32

private let receiveContacts: ContactCallback = { device, data, count, _, _ in
    guard let device, (0...16).contains(count) else { return 0 }
    let deviceID = UInt(bitPattern: device)
    let now = ProcessInfo.processInfo.systemUptime
    var contacts: [Contact] = []
    if let data {
        // MultitouchSupport 的 arm64 触点记录为 96 字节，坐标按触控板尺寸归一化。
        for index in 0..<Int(count) {
            let record = data.advanced(by: index * 96)
            let state = record.load(fromByteOffset: 20, as: Int32.self)
            guard state == 3 || state == 4 else { continue }
            let x = Double(record.load(fromByteOffset: 32, as: Float.self))
            let y = Double(record.load(fromByteOffset: 36, as: Float.self))
            guard (0...1).contains(x), (0...1).contains(y) else { continue }
            contacts.append(Contact(id: record.load(fromByteOffset: 16, as: Int32.self), x: x, y: y))
        }
    }
    let frame = contacts
    DispatchQueue.main.async { TrackpadApp.live?.receive(frame, on: deviceID, at: now) }
    return 0
}

final class TrackpadDriver {
    private typealias CreateList = @convention(c) () -> Unmanaged<CFArray>?
    private typealias Register = @convention(c) (UnsafeMutableRawPointer, ContactCallback) -> Void
    private typealias Start = @convention(c) (UnsafeMutableRawPointer, Int32) -> Int32
    private typealias Stop = @convention(c) (UnsafeMutableRawPointer) -> Int32
    private typealias Dimensions = @convention(c) (
        UnsafeMutableRawPointer, UnsafeMutablePointer<Int32>, UnsafeMutablePointer<Int32>
    ) -> Int32
    private typealias DeviceID = @convention(c) (UnsafeMutableRawPointer, UnsafeMutablePointer<UInt64>) -> Int32
    private typealias ActuatorCreate = @convention(c) (UInt64) -> Unmanaged<CFTypeRef>?
    private typealias ActuatorControl = @convention(c) (CFTypeRef) -> Int32
    private typealias ActuatorPulse = @convention(c) (CFTypeRef, Int32, UInt32, Float, Float) -> Int32

    private struct HapticFunctions {
        let deviceID: DeviceID
        let create: ActuatorCreate
        let open: ActuatorControl
        let close: ActuatorControl
        let pulse: ActuatorPulse
    }

    enum DriverError: LocalizedError {
        case missingFramework, missingSymbol(String), startFailed(Int32)

        var errorDescription: String? {
            switch self {
            case .missingFramework: "无法加载 macOS MultitouchSupport"
            case .missingSymbol(let name): "macOS 缺少触控板接口 \(name)"
            case .startFailed(let result): "无法启动触控板触点监听 (\(result))"
            }
        }
    }

    private let framework: UnsafeMutableRawPointer
    private let createList: CreateList
    private let register: Register
    private let unregister: Register
    private let start: Start
    private let stop: Stop
    private let dimensions: Dimensions
    private let haptics: HapticFunctions?
    private var retainedDevices: CFArray?
    private var devices: [UnsafeMutableRawPointer] = []
    private var actuators: [UInt: CFTypeRef] = [:]

    init() throws {
        let path = "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport"
        guard let library = dlopen(path, RTLD_NOW | RTLD_LOCAL) else { throw DriverError.missingFramework }
        func load<T>(_ name: String, as type: T.Type) throws -> T {
            guard let symbol = dlsym(library, name) else { throw DriverError.missingSymbol(name) }
            return unsafeBitCast(symbol, to: type)
        }
        do {
            createList = try load("MTDeviceCreateList", as: CreateList.self)
            register = try load("MTRegisterContactFrameCallback", as: Register.self)
            unregister = try load("MTUnregisterContactFrameCallback", as: Register.self)
            start = try load("MTDeviceStart", as: Start.self)
            stop = try load("MTDeviceStop", as: Stop.self)
            dimensions = try load("MTDeviceGetSensorSurfaceDimensions", as: Dimensions.self)
            framework = library
        } catch {
            dlclose(library)
            throw error
        }
        do {
            haptics = try HapticFunctions(
                deviceID: load("MTDeviceGetDeviceID", as: DeviceID.self),
                create: load("MTActuatorCreateFromDeviceID", as: ActuatorCreate.self),
                open: load("MTActuatorOpen", as: ActuatorControl.self),
                close: load("MTActuatorClose", as: ActuatorControl.self),
                pulse: load("MTActuatorActuate", as: ActuatorPulse.self)
            )
        } catch {
            haptics = nil
            NSLog("Trackpad Edges: 触觉反馈不可用：%@", error.localizedDescription)
        }
    }

    deinit {
        disconnect()
        dlclose(framework)
    }

    private func trackpads(in list: CFArray) -> [UnsafeMutableRawPointer] {
        (0..<CFArrayGetCount(list)).compactMap { index in
            guard let item = CFArrayGetValueAtIndex(list, index) else { return nil }
            let device = UnsafeMutableRawPointer(mutating: item)
            var width: Int32 = 0
            var height: Int32 = 0
            _ = dimensions(device, &width, &height)
            // 传感器尺寸单位为 0.01 mm，排除 Touch Bar 和纵向鼠标表面。
            return height >= 3_000 && width > height ? device : nil
        }
    }

    var availableCount: Int {
        guard let list = createList()?.takeRetainedValue() else { return 0 }
        return trackpads(in: list).count
    }

    var hapticCount: Int { actuators.count }

    func connect() throws -> Set<UInt> {
        disconnect()
        guard let list = createList()?.takeRetainedValue() else { return [] }
        retainedDevices = list
        var startFailure: Int32?
        for device in trackpads(in: list) {
            register(device, receiveContacts)
            let result = start(device, 0)
            guard result == 0 else {
                unregister(device, receiveContacts)
                startFailure = result
                NSLog("Trackpad Edges: 无法启动触控板触点监听 (%d)", result)
                continue
            }
            devices.append(device)
            if let haptics { openActuator(for: device, using: haptics) }
        }
        if devices.isEmpty, let startFailure { throw DriverError.startFailed(startFailure) }
        return Set(devices.map { UInt(bitPattern: $0) })
    }

    func disconnect() {
        if let haptics {
            for actuator in actuators.values { _ = haptics.close(actuator) }
            actuators.removeAll()
        }
        for device in devices {
            unregister(device, receiveContacts)
            _ = stop(device)
        }
        devices.removeAll()
        retainedDevices = nil
    }

    private func openActuator(for device: UnsafeMutableRawPointer, using haptics: HapticFunctions) {
        var id: UInt64 = 0
        let result = haptics.deviceID(device, &id)
        guard result == 0, let actuator = haptics.create(id)?.takeRetainedValue() else {
            NSLog("Trackpad Edges: 无法为触控板建立触觉执行器 (设备查询状态 %d)", result)
            return
        }
        let opened = haptics.open(actuator)
        guard opened == 0 else {
            NSLog("Trackpad Edges: 无法打开触觉执行器 (%d)", opened)
            return
        }
        actuators[UInt(bitPattern: device)] = actuator
    }

    @discardableResult
    func playStrongHaptic(on device: UInt) -> Bool {
        guard let haptics, let actuator = actuators[device] else { return false }
        // 波形 6 在已测试的 Magic Trackpad 上产生一次强触觉脉冲。
        let result = haptics.pulse(actuator, 6, 0, 0, 2)
        guard result == 0 else {
            NSLog("Trackpad Edges: 强触觉脉冲发送失败 (%d)", result)
            _ = haptics.close(actuator)
            actuators.removeValue(forKey: device)
            return false
        }
        return true
    }
}

final class TrackpadDeviceMonitor {
    private let port: IONotificationPortRef
    private let onChange: () -> Void
    private var registrations: [io_iterator_t] = []

    init?(onChange: @escaping () -> Void) {
        guard let port = IONotificationPortCreate(kIOMainPortDefault) else {
            NSLog("Trackpad Edges: 无法创建触控板连接通知端口")
            return nil
        }
        self.port = port
        self.onChange = onChange
        IONotificationPortSetDispatchQueue(port, .main)

        let context = Unmanaged.passUnretained(self).toOpaque()
        var initialCount = 0
        for notification in [kIOFirstMatchNotification, kIOTerminatedNotification] {
            var iterator: io_iterator_t = 0
            let result = IOServiceAddMatchingNotification(
                port, notification, IOServiceMatching("AppleMultitouchDevice"),
                { context, iterator in
                    guard TrackpadDeviceMonitor.drain(iterator) > 0 else { return }
                    let monitor = Unmanaged<TrackpadDeviceMonitor>.fromOpaque(context!).takeUnretainedValue()
                    monitor.onChange()
                }, context, &iterator
            )
            guard result == KERN_SUCCESS else {
                NSLog("Trackpad Edges: 无法注册触控板连接通知 %@ (%d)", notification, result)
                return nil
            }
            registrations.append(iterator)
            // 必须读完初始迭代器，IOKit 才会发送后续设备通知。
            let count = Self.drain(iterator)
            if notification == kIOFirstMatchNotification { initialCount = count }
        }
        NSLog("Trackpad Edges: 已监听触控板连接变化，当前匹配 %d 个设备", initialCount)
    }

    deinit {
        IONotificationPortSetDispatchQueue(port, nil)
        for iterator in registrations { IOObjectRelease(iterator) }
        IONotificationPortDestroy(port)
    }

    private static func drain(_ iterator: io_iterator_t) -> Int {
        var count = 0
        while case let service = IOIteratorNext(iterator), service != 0 {
            IOObjectRelease(service)
            count += 1
        }
        return count
    }
}
