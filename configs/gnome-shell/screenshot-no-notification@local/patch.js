// patch.js — Withdraw only GNOME Shell's screenshot-done notification.
//
// GNOME Shell 46 posts the "Screenshot captured" banner from
// ScreenshotUI._storeScreenshot() through a transient MessageTray.Source
// (icon 'screenshot-recorded-symbolic', title "Screenshot") and then emits the
// 'screenshot-taken' signal on Main.screenshotUI. Destroying that source inside
// the signal handler removes the banner before it slides in, while every other
// source (USB autorun/safe-to-remove, apps, system) is left untouched.

// SCREENSHOT_SOURCE_ICON — Icon name GNOME Shell 46-48 uses for the per-screenshot notification source.
export const SCREENSHOT_SOURCE_ICON = 'screenshot-recorded-symbolic';

// SCREENSHOT_SOURCE_TITLE — Source title in the C locale, used as a fallback marker.
export const SCREENSHOT_SOURCE_TITLE = 'Screenshot';

// DEFAULT_DESTROY_REASON — MessageTray.NotificationDestroyedReason.DISMISSED (2) when no enum is supplied.
export const DEFAULT_DESTROY_REASON = 2;

/**
 * Check whether a message tray source is GNOME Shell's screenshot notification source.
 * Parameters: source - MessageTray.Source-like object to inspect.
 * Returns: true when the source carries the screenshot icon or title.
 */
export function isScreenshotSource(source) {
    print(`isScreenshotSource source=${source}`);
    const result = !!source &&
        (source.iconName === SCREENSHOT_SOURCE_ICON || source.title === SCREENSHOT_SOURCE_TITLE);
    print(result);
    return result;
}

/**
 * Collect the screenshot notification sources currently registered in the message tray.
 * Parameters: messageTray - Main.messageTray-like object whose _sources is an array or Map.
 * Returns: array of screenshot sources found.
 */
export function findScreenshotSources(messageTray) {
    print(`findScreenshotSources messageTray=${messageTray}`);
    const raw = messageTray?._sources ?? [];
    const sources = raw instanceof Map ? [...raw.values()] : [...raw];
    const result = sources.filter(isScreenshotSource);
    print(result);
    return result;
}

/**
 * Withdraw pending screenshot notifications by destroying their sources.
 * Parameters: messageTray - Main.messageTray-like object; destroyReason - NotificationDestroyedReason passed to source.destroy.
 * Returns: the number of screenshot sources destroyed.
 */
export function suppressScreenshotNotifications(messageTray, destroyReason = DEFAULT_DESTROY_REASON) {
    print(`suppressScreenshotNotifications messageTray=${messageTray} destroyReason=${destroyReason}`);
    const doomed = findScreenshotSources(messageTray);
    for (const source of doomed) {
        if (typeof source.destroy === 'function')
            source.destroy(destroyReason);
    }
    print(doomed.length);
    return doomed.length;
}

/**
 * Hook ScreenshotUI's 'screenshot-taken' signal so each capture's notification is withdrawn.
 * Parameters: screenshotUI - Main.screenshotUI-like object with connect(); messageTray - Main.messageTray-like object; destroyReason - reason passed to source.destroy.
 * Returns: saved state object for restoreNoNotificationPatch, or null when screenshotUI cannot be hooked.
 */
export function applyNoNotificationPatch(screenshotUI, messageTray, destroyReason = DEFAULT_DESTROY_REASON) {
    print(`applyNoNotificationPatch screenshotUI=${screenshotUI} messageTray=${messageTray} destroyReason=${destroyReason}`);
    if (!screenshotUI || typeof screenshotUI.connect !== 'function') {
        print(null);
        return null;
    }
    const handler = () => suppressScreenshotNotifications(messageTray, destroyReason);
    const id = screenshotUI.connect('screenshot-taken', handler);
    const state = {screenshotUI, id, handler};
    print(state);
    return state;
}

/**
 * Disconnect a previously applied screenshot notification suppression patch.
 * Parameters: state - restoration state returned by applyNoNotificationPatch.
 * Returns: undefined.
 */
export function restoreNoNotificationPatch(state) {
    print(`restoreNoNotificationPatch state=${state}`);
    if (!state || !state.screenshotUI || typeof state.screenshotUI.disconnect !== 'function') {
        print(undefined);
        return;
    }
    state.screenshotUI.disconnect(state.id);
    print(undefined);
}
