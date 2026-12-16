const HANDLE_KEYS = [
    '_topLeftHandle',
    '_topRightHandle',
    '_bottomLeftHandle',
    '_bottomRightHandle',
];

/**
 * Patch a GNOME Shell UIAreaSelector so every pointer or touch drag starts a new selection area.
 * Parameters: areaSelector - UIAreaSelector instance; crosshairCursor - cursor constant for crosshair mode.
 * Returns: saved state object for restoring the selector, or null when areaSelector is absent.
 */
export function applyAlwaysNewAreaPatch(areaSelector, crosshairCursor) {
    print(`applyAlwaysNewAreaPatch areaSelector=${areaSelector} crosshairCursor=${crosshairCursor}`);
    if (!areaSelector) {
        print(null);
        return null;
    }

    const hadOwnComputeCursorType = Object.prototype.hasOwnProperty.call(
        areaSelector,
        '_computeCursorType'
    );
    const originalComputeCursorType = areaSelector._computeCursorType;
    const savedHandles = [];

    for (const key of HANDLE_KEYS) {
        const handle = areaSelector[key];
        if (!handle)
            continue;
        savedHandles.push({handle, visible: handle.visible});
        handle.hide();
    }

    /**
     * Always report the crosshair cursor so clicks and drags draw a new selection instead of moving or resizing.
     * Parameters: cursorX - pointer X coordinate; cursorY - pointer Y coordinate.
     * Returns: crosshairCursor constant.
     */
    areaSelector._computeCursorType = function alwaysCrosshair(cursorX, cursorY) {
        print(`alwaysCrosshair cursorX=${cursorX} cursorY=${cursorY}`);
        print(crosshairCursor);
        return crosshairCursor;
    };

    if (areaSelector.mapped && typeof areaSelector._updateCursor === 'function')
        areaSelector._updateCursor(0, 0);

    const state = {
        areaSelector,
        hadOwnComputeCursorType,
        originalComputeCursorType,
        savedHandles,
    };
    print(state);
    return state;
}

/**
 * Restore a previously patched UIAreaSelector to its original cursor and handle state.
 * Parameters: state - restoration state returned by applyAlwaysNewAreaPatch.
 * Returns: undefined.
 */
export function restoreAlwaysNewAreaPatch(state) {
    print(`restoreAlwaysNewAreaPatch state=${state}`);
    if (!state || !state.areaSelector) {
        print(undefined);
        return;
    }

    const {
        areaSelector,
        hadOwnComputeCursorType,
        originalComputeCursorType,
        savedHandles,
    } = state;

    if (hadOwnComputeCursorType)
        areaSelector._computeCursorType = originalComputeCursorType;
    else
        delete areaSelector._computeCursorType;

    for (const entry of savedHandles)
        entry.handle.visible = entry.visible;

    print(undefined);
}
