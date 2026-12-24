# 0005: Layers that point one way, and a core that knows no windows

The core has been apart since the first commit, 18 December 2026. The other layers came the same day and the next.

## What was decided

The app is a Swift package of several targets. `MarginApp` uses `MarginUI`, `MarginCore`, `FormReading` and `PrivateStore`. None of those four knows another, and none knows `MarginApp`. `Margin` holds nothing but the start.

## Why

- What decides whether something private leaks is in `MarginCore`, and can be tested without a window.
- The compiler refuses an import that points the wrong way, so nobody has to watch for it.
- An executable is hard to reach from tests. With everything in `MarginApp`, tests can reach the whole app.

No longer argument was written down at the time. This is what can be read from the code and from [ARCHITECTURE.md](../ARCHITECTURE.md).

## What else there was

- *One target for the whole app.* The first version had the window in the executable itself, beside the core. It was replaced when the window was built anew.

## What follows

- Views take plain values and closures, so each can be drawn and tested without a document.
- The same thing has a type in more than one layer: a signature is strokes in `MarginUI`, a shape in `MarginCore` and a record in `PrivateStore`. `MarginApp` translates between them, and two types may have the same name, such as `LastLook`.
- There is no layer that all of them share, so each has ceilings of its own: `Limits` exists three times.
- `MarginApp` is by far the largest part, and the only place where things of different layers meet.
