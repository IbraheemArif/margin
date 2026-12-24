#include <CoreText/CoreText.h>

/// Asks macOS for a font by its name when the tests are loaded, before the first of them runs.
///
/// Tests run on as many threads as the Mac has cores. If all of them ask for the first time at the same moment, macOS
/// may never answer any of them, and the tests stand still for ever. Swift Testing has no place for something that has
/// to be done once before every test, whichever of them were chosen, so it is done here. The app asks in
/// `Theme.prepare`.
__attribute__((constructor)) static void askForTheFirstFont(void) {
  CTFontRef font = CTFontCreateWithName(CFSTR("Times New Roman"), 12, NULL);
  if (font != NULL) CFRelease(font);
}
