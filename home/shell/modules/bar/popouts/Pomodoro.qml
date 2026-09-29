import qs.modules.pomodoro as PomodoroPanel

// The pomodoro clock, opened by hovering its bar entry. Only the clock and its
// controls: the durations and toggles are on the Settings tab of the SUPER+P
// drawer, which can take the keyboard.
PomodoroPanel.TimerView {
    // Same width as the minimised-windows popout, for the same reason: a size
    // token of its own would need a plugin rebuild (see tokens.hpp).
    width: 320
}
