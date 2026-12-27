/// What sort of thing a device is. Each kind has one drawing on the desk.
public enum DeviceKind: String, Codable, Sendable, CaseIterable {
    case router, camera, doorbell, chime, plug, bulb, oven, fridge, dishwasher, television, setTopBox
    case laptop, tablet, phone, thermostat, garage, sensor, printer, speaker, console, desktop, storage
    case watch, hub, vacuum, laundry, lightSwitch, display, litterBox, petFeeder, unknown
}
