//
//  CrenelApp.swift
//  Crenel
//
//  Created by Aykhan Gadirli on 14.07.26.
//

import SwiftUI

@main
struct CrenelApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra("Crenel", image: "MenuBarIcon") {
            CrenelMenuBarContent(appDelegate: appDelegate, appState: appDelegate.appState)
        }
        .menuBarExtraStyle(.menu)
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") { appDelegate.showDesktop(section: .settings) }
                    .keyboardShortcut(",")
            }
            CommandGroup(after: .appSettings) {
                Button("Open Crenel") { appDelegate.showDesktop() }
                    .keyboardShortcut("0", modifiers: .command)
            }
        }
    }
}

private struct CrenelMenuBarContent: View {
    let appDelegate: AppDelegate
    @ObservedObject var appState: AppState

    var body: some View {
        Button("Open Crenel", systemImage: "macbook") {
            appDelegate.showDesktop()
        }

        Button("Open Agent", systemImage: "text.bubble") {
            appDelegate.showAgentWindow()
        }

        Button("Show Notch", systemImage: "rectangle.topthird.inset.filled") {
            appDelegate.showCrenel()
        }

        if appState.meetingFlow.isRecording {
            Button("Stop Recording", systemImage: "stop.circle") {
                appDelegate.stopRecordingFlow()
            }
            .keyboardShortcut("r")

            Button(
                appState.recordingCaptureStatus.isPaused ? "Resume Recording" : "Pause Recording",
                systemImage: appState.recordingCaptureStatus.isPaused ? "play.circle" : "pause.circle"
            ) {
                appDelegate.crenelActions.togglePause()
            }

            Button("Toggle Meeting Mic", systemImage: "mic.badge.plus") {
                appDelegate.toggleMeetingMicrophoneGate()
            }
            .keyboardShortcut("m", modifiers: [.command, .option])
        } else {
            Button("Start Recording", systemImage: "record.circle") {
                appDelegate.startManualRecording()
            }
            .keyboardShortcut("r")
            .disabled(!appState.meetingFlow.canStartRecording)
        }

        Button("Refresh Calendar", systemImage: "calendar.badge.clock") {
            appDelegate.refreshCalendar()
        }

        Divider()

        Button("Settings…", systemImage: "gearshape") { appDelegate.showDesktop(section: .settings) }
            .keyboardShortcut(",")

        Divider()

        Button("Quit", systemImage: "power", role: .destructive) {
            appDelegate.quit()
        }
        .keyboardShortcut("q")
    }
}
