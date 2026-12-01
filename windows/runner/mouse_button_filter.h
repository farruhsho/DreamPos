#ifndef RUNNER_MOUSE_BUTTON_FILTER_H_
#define RUNNER_MOUSE_BUTTON_FILTER_H_

#include <windows.h>

// Hides from the Flutter view the mouse buttons that were pressed outside it.
//
// A native modal dialog (the "Открытие" file dialog of the product photo)
// closed by a double click closes on the second button-down; the rest of
// that click (WM_MOUSEMOVE with MK_LBUTTON, WM_LBUTTONUP) goes to the window
// under the cursor, the Flutter view. The engine turns a move with a button
// it has not seen go down into a press, and a later real press into a move:
// either a phantom tap on the widget under the dialog's file list, or a lost
// first click after the dialog closed (wxWidgets #25446, Blender T75962).
//
// The filter remembers which buttons went down in the view: a button-up of
// any other button is dropped (unless the view holds the mouse capture: the
// engine then has a press in progress and must see its end), and its flag is cleared from WM_MOUSEMOVE, so
// the engine sees a plain hover. Touch and pen input (promoted mouse
// messages) is passed through unchanged. A drag that starts outside the
// window and enters it with the button held is a hover, as in native Win32.
class MouseButtonFilter {
 public:
  // Subclasses |view| (the Flutter view's child HWND). One view per process.
  static void Install(HWND view);

  // Restores the original window procedure (before the view is destroyed).
  static void Uninstall();

 private:
  static LRESULT CALLBACK WndProc(HWND hwnd, UINT message, WPARAM wparam,
                                  LPARAM lparam);
};

#endif  // RUNNER_MOUSE_BUTTON_FILTER_H_
