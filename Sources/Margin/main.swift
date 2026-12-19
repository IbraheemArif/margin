import AppKit
import MarginApp

// The app itself is in MarginApp, where the tests can reach it.
MainActor.assumeIsolated { MarginApplication.run() }
