"""Start Kitty without GLFW's extra X11 activation request after mapping."""

import sys

from kitty import fast_data_types, main

# Public GLFW hint, missing from the Python constants in Ubuntu's Kitty 0.32.
GLFW_FOCUS_ON_SHOW = 0x0002000C


def initialize_backend(glfw_module, *args, **kwargs):
    """Apply the window hint after initialization and before window creation.

    Parameters: glfw_module - Kitty display backend; args - positional debug
        settings; kwargs - named backend settings.
    Returns: None.
    """
    print(f"glfw_module={glfw_module} args={args} kwargs={kwargs}", file=sys.stderr)
    initialize(glfw_module, *args, **kwargs)
    if glfw_module == "x11":
        fast_data_types.glfw_window_hint(GLFW_FOCUS_ON_SHOW, 0)
    print(None, file=sys.stderr)


if hasattr(main, "init_glfw_module") and hasattr(fast_data_types, "glfw_window_hint"):
    initialize = main.init_glfw_module
    main.init_glfw_module = initialize_backend
else:
    print("Kitty lacks the focus-on-show hook, using native startup", file=sys.stderr)
main.main()
