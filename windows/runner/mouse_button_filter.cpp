#include "mouse_button_filter.h"

namespace {

HWND g_view = nullptr;
WNDPROC g_original = nullptr;

// MK_* flags of the buttons that went down inside the view.
WPARAM g_pressed = 0;

constexpr WPARAM kButtonFlags =
    MK_LBUTTON | MK_RBUTTON | MK_MBUTTON | MK_XBUTTON1 | MK_XBUTTON2;

// Mouse messages Windows promotes from touch or pen carry this signature.
bool IsTouchOrPen() {
  constexpr LPARAM kSignatureMask = 0xFFFFFF00;
  constexpr LPARAM kSignature = 0xFF515700;
  return (GetMessageExtraInfo() & kSignatureMask) == kSignature;
}

// The MK_* flag of a button message, 0 for other messages.
WPARAM ButtonOf(UINT message, WPARAM wparam) {
  switch (message) {
    case WM_LBUTTONDOWN:
    case WM_LBUTTONUP:
    case WM_LBUTTONDBLCLK:
      return MK_LBUTTON;
    case WM_RBUTTONDOWN:
    case WM_RBUTTONUP:
    case WM_RBUTTONDBLCLK:
      return MK_RBUTTON;
    case WM_MBUTTONDOWN:
    case WM_MBUTTONUP:
    case WM_MBUTTONDBLCLK:
      return MK_MBUTTON;
    case WM_XBUTTONDOWN:
    case WM_XBUTTONUP:
    case WM_XBUTTONDBLCLK:
      return GET_XBUTTON_WPARAM(wparam) == XBUTTON1 ? MK_XBUTTON1
                                                    : MK_XBUTTON2;
    default:
      return 0;
  }
}

// Whether the logical |button| (MK_*) is down as of the input this thread
// has already taken from its queue. GetKeyState, not GetAsyncKeyState: a
// sent WM_KILLFOCUS / WM_CAPTURECHANGED can arrive while the matching
// WM_*BUTTONUP is still queued; the physical state would already say "up"
// and that real up would then be dropped as foreign.
bool IsHeld(WPARAM button) {
  const bool swapped = GetSystemMetrics(SM_SWAPBUTTON) != 0;
  int vk = 0;
  switch (button) {
    case MK_LBUTTON:
      vk = swapped ? VK_RBUTTON : VK_LBUTTON;
      break;
    case MK_RBUTTON:
      vk = swapped ? VK_LBUTTON : VK_RBUTTON;
      break;
    case MK_MBUTTON:
      vk = VK_MBUTTON;
      break;
    case MK_XBUTTON1:
      vk = VK_XBUTTON1;
      break;
    case MK_XBUTTON2:
      vk = VK_XBUTTON2;
      break;
    default:
      return false;
  }
  return (GetKeyState(vk) & 0x8000) != 0;
}

// Forgets the presses whose button is no longer held (the up went to
// another window: a dialog opened, another window took the capture).
void ForgetReleased() {
  static const WPARAM kButtons[] = {MK_LBUTTON, MK_RBUTTON, MK_MBUTTON,
                                    MK_XBUTTON1, MK_XBUTTON2};
  for (const WPARAM b : kButtons) {
    if ((g_pressed & b) != 0 && !IsHeld(b)) {
      g_pressed &= ~b;
    }
  }
}

}  // namespace

void MouseButtonFilter::Install(HWND view) {
  if (view == nullptr || g_view != nullptr) {
    return;
  }
  g_original = reinterpret_cast<WNDPROC>(SetWindowLongPtrW(
      view, GWLP_WNDPROC, reinterpret_cast<LONG_PTR>(&WndProc)));
  if (g_original == nullptr) {
    return;
  }
  g_view = view;
  g_pressed = 0;
}

void MouseButtonFilter::Uninstall() {
  if (g_view == nullptr) {
    return;
  }
  // Only when nobody subclassed the view after us.
  if (reinterpret_cast<WNDPROC>(GetWindowLongPtrW(g_view, GWLP_WNDPROC)) ==
      &WndProc) {
    SetWindowLongPtrW(g_view, GWLP_WNDPROC,
                      reinterpret_cast<LONG_PTR>(g_original));
  }
  g_view = nullptr;
  g_pressed = 0;
}

LRESULT CALLBACK MouseButtonFilter::WndProc(HWND hwnd, UINT message,
                                            WPARAM wparam, LPARAM lparam) {
  WNDPROC original = g_original;
  switch (message) {
    case WM_LBUTTONDOWN:
    case WM_RBUTTONDOWN:
    case WM_MBUTTONDOWN:
    case WM_XBUTTONDOWN:
    case WM_LBUTTONDBLCLK:
    case WM_RBUTTONDBLCLK:
    case WM_MBUTTONDBLCLK:
    case WM_XBUTTONDBLCLK:
      if (!IsTouchOrPen()) {
        g_pressed |= ButtonOf(message, wparam);
      }
      break;

    case WM_LBUTTONUP:
    case WM_RBUTTONUP:
    case WM_MBUTTONUP:
    case WM_XBUTTONUP: {
      if (IsTouchOrPen()) {
        break;
      }
      const WPARAM button = ButtonOf(message, wparam);
      // While the view holds the capture the engine has a press in
      // progress (it captures on its down): always let that up through.
      if ((g_pressed & button) == 0 && GetCapture() != hwnd) {
        // The press began outside the view: the engine never saw it go down.
        return message == WM_XBUTTONUP ? TRUE : 0;
      }
      g_pressed &= ~button;
      break;
    }

    case WM_MOUSEMOVE: {
      if (IsTouchOrPen()) {
        break;
      }
      // A recorded button no longer in the flags was released elsewhere.
      g_pressed &= (wparam & kButtonFlags);
      const WPARAM foreign = (wparam & kButtonFlags) & ~g_pressed;
      if (foreign != 0) {
        return CallWindowProcW(original, hwnd, message, wparam & ~foreign,
                               lparam);
      }
      break;
    }

    case WM_CAPTURECHANGED:
    case WM_KILLFOCUS:
    case WM_CANCELMODE:
      ForgetReleased();
      break;

    case WM_NCDESTROY:
      // The view goes away without Uninstall: unhook before the last message.
      if (hwnd == g_view) {
        SetWindowLongPtrW(hwnd, GWLP_WNDPROC,
                          reinterpret_cast<LONG_PTR>(original));
        g_view = nullptr;
        g_pressed = 0;
      }
      break;
  }
  return CallWindowProcW(original, hwnd, message, wparam, lparam);
}
