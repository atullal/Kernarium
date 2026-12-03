// SPDX-License-Identifier: GPL-2.0-or-later

import GameController
import GuestHostCore

@MainActor
final class KernariumPhysicalInput: GuestHardwareSink {
    let keyboard = GuestHardwareInput(reconcilesCapsLock: false)
    private var controller: GCController?
    private var gamepadActive = false

    init() {
        keyboard.sink = self
        keyboard.isActive = true
    }

    func hardwareKey(usage: UInt32, pressed: Bool) {
        kernarium_runtime_loader_send_keyboard_usage(usage, pressed)
    }

    func hardwarePointer(_ report: PointerReport) {}
    func hardwareMouse(dx: Int32, dy: Int32, buttons: UInt32, wheel: Int32, horizontalWheel: Int32) {}
    func hardwareKeyboardUsed() {}
    func hardwarePointerUsed() {}

    func setGamepadActive(_ active: Bool) {
        gamepadActive = active
        refreshController()
    }

    func refreshController() {
        let next = gamepadActive
            ? GCController.controllers().first { $0.extendedGamepad != nil }
            : nil
        guard next !== controller else { return }
        if let old = controller?.extendedGamepad {
            old.valueChangedHandler = nil
            var released = kernarium_runtime_gamepad_report()
            kernarium_runtime_loader_send_gamepad(&released)
        }
        controller = next
        guard let next, let pad = next.extendedGamepad else { return }
        next.handlerQueue = .main
        pad.valueChangedHandler = { [weak self] pad, _ in
            MainActor.assumeIsolated {
                guard self?.controller?.extendedGamepad === pad else { return }
                self?.send(pad)
            }
        }
        send(pad)
    }

    private func send(_ pad: GCExtendedGamepad) {
        var report = kernarium_runtime_gamepad_report()
        let buttons: [(GCControllerButtonInput?, Int)] = [
            (pad.buttonA, KERNARIUM_GAMEPAD_SOUTH),
            (pad.buttonB, KERNARIUM_GAMEPAD_EAST),
            (pad.buttonX, KERNARIUM_GAMEPAD_WEST),
            (pad.buttonY, KERNARIUM_GAMEPAD_NORTH),
            (pad.leftShoulder, KERNARIUM_GAMEPAD_LEFT_SHOULDER),
            (pad.rightShoulder, KERNARIUM_GAMEPAD_RIGHT_SHOULDER),
            (pad.buttonOptions, KERNARIUM_GAMEPAD_SELECT),
            (pad.buttonMenu, KERNARIUM_GAMEPAD_START),
            (pad.buttonHome, KERNARIUM_GAMEPAD_MODE),
            (pad.leftThumbstickButton, KERNARIUM_GAMEPAD_LEFT_STICK),
            (pad.rightThumbstickButton, KERNARIUM_GAMEPAD_RIGHT_STICK),
        ]
        for (button, mask) in buttons where button?.isPressed == true {
            report.buttons |= UInt32(mask)
        }
        report.left_x = stickAxis(pad.leftThumbstick.xAxis.value)
        report.left_y = stickAxis(-pad.leftThumbstick.yAxis.value)
        report.right_x = stickAxis(pad.rightThumbstick.xAxis.value)
        report.right_y = stickAxis(-pad.rightThumbstick.yAxis.value)
        report.left_trigger = triggerAxis(pad.leftTrigger.value)
        report.right_trigger = triggerAxis(pad.rightTrigger.value)
        report.dpad_x = Int8(pad.dpad.xAxis.value.rounded())
        report.dpad_y = Int8(-pad.dpad.yAxis.value.rounded())
        kernarium_runtime_loader_send_gamepad(&report)
    }

    private func stickAxis(_ value: Float) -> Int16 {
        Int16((max(-1, min(1, value)) * 32767).rounded())
    }

    private func triggerAxis(_ value: Float) -> UInt16 {
        UInt16((max(0, min(1, value)) * 32767).rounded())
    }
}
