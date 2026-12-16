import Meta from 'gi://Meta';

import {Extension} from 'resource:///org/gnome/shell/extensions/extension.js';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';

import {applyAlwaysNewAreaPatch, restoreAlwaysNewAreaPatch} from './patch.js';

export default class ScreenshotAlwaysNewAreaExtension extends Extension {
    /**
     * Patch GNOME Shell's screenshot area selector to always draw a new selection.
     * Parameters: none.
     * Returns: undefined.
     */
    enable() {
        print('ScreenshotAlwaysNewAreaExtension.enable parameters=none');
        this._patchState = applyAlwaysNewAreaPatch(
            Main.screenshotUI?._areaSelector ?? null,
            Meta.Cursor.CROSSHAIR
        );
        print(undefined);
    }

    /**
     * Restore GNOME Shell's screenshot area selector to stock move/resize behavior.
     * Parameters: none.
     * Returns: undefined.
     */
    disable() {
        print('ScreenshotAlwaysNewAreaExtension.disable parameters=none');
        restoreAlwaysNewAreaPatch(this._patchState);
        this._patchState = null;
        print(undefined);
    }
}
