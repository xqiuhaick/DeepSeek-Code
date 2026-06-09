import Foundation

// MARK: - Schedule engine
// A simple in-app scheduler. Polls once a minute and fires any enabled task whose
// `nextRun` is due. (Only runs while the app is open — matching the Electron app's
// in-process scheduler rather than a launchd job.)

@MainActor
final class ScheduleEngine {
    private var timer: Timer?
    private var fire: ((ScheduledTask) -> Void)?
    private var tasksProvider: (() -> [ScheduledTask])?

    func start(fire: @escaping (ScheduledTask) -> Void,
               tasks: @escaping () -> [ScheduledTask]) {
        self.fire = fire
        self.tasksProvider = tasks
        timer?.invalidate()
        let timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        self.timer = timer
        tick()
    }

    private func tick() {
        let now = Date()
        guard let tasks = tasksProvider?() else { return }
        for task in tasks where task.enabled {
            if let next = task.nextRun, next <= now {
                fire?(task)
            }
        }
    }
}
