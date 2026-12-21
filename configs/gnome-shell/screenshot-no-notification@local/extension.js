import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import * as MessageTray from 'resource:///org/gnome/shell/ui/messageTray.js';

import {Extension} from 'resource:///org/gnome/shell/extensions/extension.js';

import {applyNoNotificationPatch, restoreNoNotificationPatch} from './patch.js';

export default class ScreenshotNoNotificationExtension extends Extension {
    /**
     * Hook the screenshot-taken signal so the "Screenshot captured" banner is withdrawn; other notifications stay.
     * Parameters: none.
     * Returns: undefined.
     */
    enable() {
        print('ScreenshotNoNotificationExtension.enable parameters=none');
        this._patchState = applyNoNotificationPatch(
            Main.screenshotUI ?? null,
            Main.messageTray ?? null,
            MessageTray.NotificationDestroyedReason?.DISMISSED ?? 2
        );
        print(undefined);
    }

    /**
     * Disconnect the screenshot-taken hook and restore stock screenshot notifications.
     * Parameters: none.
     * Returns: undefined.
     */
    disable() {
        print('ScreenshotNoNotificationExtension.disable parameters=none');
        restoreNoNotificationPatch(this._patchState);
        this._patchState = null;
        print(undefined);
    }
}
