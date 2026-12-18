import Foundation

extension AppModel {
    /// Applies a command from any remote (Watch, iPhone) to this device's prompter.
    func perform(_ message: RemoteMessage) {
        let e = engine
        switch message.command {
        case .toggle:
            // Nothing on screen yet: open the prompter instead of scrolling an invisible one.
            if !prompterOpen { requestStart() } else { e.toggle() }
        case .start:
            if !prompterOpen { requestStart() } else if !e.isBusy { e.play() }
        case .back: e.jump(lines: -3)
        case .forward: e.jump(lines: 3)
        case .restart: e.restart()
        case .faster: settings.speed = min(settings.speed + 0.5, PrompterSettings.speedRange.upperBound)
        case .slower: settings.speed = max(settings.speed - 0.5, PrompterSettings.speedRange.lowerBound)
        case .setSpeed:
            if let v = message.value, v.isFinite {
                settings.speed = min(max((v * 2).rounded() / 2, PrompterSettings.speedRange.lowerBound),
                                     PrompterSettings.speedRange.upperBound)
            }
        case .toggleRecord: if settings.showCamera { camera.toggleRecording() }
        case .toggleMode: settings.mode = settings.mode == .scroll ? .voice : .scroll
        case .switchLanguage: switchVoiceLanguage()
        }
    }

    func remoteState(deviceName: String) -> RemoteState {
        let e = engine
        return RemoteState(
            title: prompterScript?.displayTitle ?? "",
            hasScript: e.hasText,
            prompterOpen: prompterOpen,
            isPlaying: e.isPlaying,
            countdown: e.countdownValue,
            progress: e.progress,
            remainingSeconds: e.remainingSeconds,
            speed: settings.speed,
            voiceMode: settings.mode == .voice,
            language: currentVoiceLanguage.name,
            otherLanguage: secondVoiceLanguage?.name ?? "",
            cameraOn: settings.showCamera && camera.isOn,
            recording: camera.isRecording,
            deviceName: deviceName)
    }
}
