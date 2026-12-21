import Gio from 'gi://Gio';

const [patchPath, extPath] = ARGV;
const patchUrl = Gio.File.new_for_path(patchPath).get_uri();
const {
    applyNoNotificationPatch,
    restoreNoNotificationPatch,
    findScreenshotSources,
    suppressScreenshotNotifications,
    isScreenshotSource,
    SCREENSHOT_SOURCE_ICON,
} = await import(patchUrl);

/**
 * Create a fake message tray source tracking destruction.
 * Parameters: title - source title; iconName - source icon name.
 * Returns: source object with a destroy method.
 */
function makeSource(title, iconName) {
    print(`makeSource title=${title} iconName=${iconName}`);
    const source = {
        title,
        iconName,
        destroyed: 0,
        destroyReason: null,
        destroy(reason) {
            print(`source.destroy reason=${reason}`);
            this.destroyed++;
            this.destroyReason = reason;
            print(undefined);
        },
    };
    print(source);
    return source;
}

/**
 * Create a fake Main.screenshotUI with connect/disconnect/emit.
 * Parameters: none.
 * Returns: fake screenshot UI object.
 */
function makeFakeScreenshotUI() {
    print('makeFakeScreenshotUI parameters=none');
    const ui = {
        handlers: new Map(),
        nextId: 42,
        connect(signal, callback) {
            print(`connect signal=${signal}`);
            const id = this.nextId++;
            this.handlers.set(id, {signal, callback});
            print(id);
            return id;
        },
        disconnect(id) {
            print(`disconnect id=${id}`);
            this.handlers.delete(id);
            print(undefined);
        },
        emit(signal) {
            print(`emit signal=${signal}`);
            for (const entry of this.handlers.values()) {
                if (entry.signal === signal)
                    entry.callback();
            }
            print(undefined);
        },
    };
    print(ui);
    return ui;
}

/**
 * Assert a condition or throw with a descriptive message.
 * Parameters: condition - boolean assertion; message - failure description.
 * Returns: undefined.
 */
function assert(condition, message) {
    print(`assert condition=${condition} message=${message}`);
    if (!condition)
        throw new Error(`Assertion failed: ${message}`);
    print(undefined);
}

/**
 * Exercise source matching, suppression, and patch apply/restore behavior.
 * Parameters: none.
 * Returns: undefined.
 */
function runTests() {
    print('runTests parameters=none');

    const screenshotSource = makeSource('Screenshot', SCREENSHOT_SOURCE_ICON);
    const usbSource = makeSource('USB drive', 'drive-removable-media-symbolic');
    const appSource = makeSource('Some App', 'application-x-executable-symbolic');

    assert(isScreenshotSource(screenshotSource), 'icon-matching source must be a screenshot source');
    assert(isScreenshotSource(makeSource('Screenshot', 'other-icon')), 'title-matching source must be a screenshot source');
    assert(!isScreenshotSource(usbSource), 'USB source must not match');
    assert(!isScreenshotSource(appSource), 'app source must not match');
    assert(!isScreenshotSource(null), 'null must not match');

    // Array-backed _sources (GNOME Shell 46 style).
    const tray = {_sources: [usbSource, screenshotSource, appSource]};
    const found = findScreenshotSources(tray);
    assert(found.length === 1 && found[0] === screenshotSource, 'array tray must find exactly the screenshot source');

    const suppressed = suppressScreenshotNotifications(tray, 2);
    assert(suppressed === 1, 'one screenshot notification must be suppressed');
    assert(screenshotSource.destroyed === 1 && screenshotSource.destroyReason === 2, 'screenshot source must be destroyed with the given reason');
    assert(usbSource.destroyed === 0 && appSource.destroyed === 0, 'USB and app sources must stay untouched');

    // Map-backed _sources variant.
    const mapTray = {_sources: new Map([[1, usbSource], [2, makeSource('Screenshot', SCREENSHOT_SOURCE_ICON)]])};
    assert(findScreenshotSources(mapTray).length === 1, 'map tray must find the screenshot source');
    assert(suppressScreenshotNotifications(mapTray) === 1, 'map tray suppression must destroy only the screenshot source');

    // Patch lifecycle: connect on apply, withdraw on screenshot-taken, disconnect on restore.
    const ui = makeFakeScreenshotUI();
    const freshScreenshot = makeSource('Screenshot', SCREENSHOT_SOURCE_ICON);
    const tray2 = {_sources: [freshScreenshot, usbSource]};
    const state = applyNoNotificationPatch(ui, tray2, 2);
    assert(state !== null && state.id === 42, 'apply must connect and return state with the signal id');
    ui.emit('screenshot-taken');
    assert(freshScreenshot.destroyed === 1, 'screenshot-taken must withdraw the screenshot notification');
    assert(usbSource.destroyed === 0, 'screenshot-taken must not touch other sources');
    restoreNoNotificationPatch(state);
    ui.emit('screenshot-taken');
    assert(freshScreenshot.destroyed === 1, 'after restore no further suppression must happen');
    assert(applyNoNotificationPatch(null, tray2) === null, 'apply without screenshotUI must return null');
    restoreNoNotificationPatch(null);

    const [ok, bytes] = Gio.File.new_for_path(extPath).load_contents(null);
    assert(ok, 'extension.js must be readable');
    const source = new TextDecoder().decode(bytes);
    assert(source.includes('applyNoNotificationPatch'), 'extension.js must call applyNoNotificationPatch');
    assert(source.includes('restoreNoNotificationPatch'), 'extension.js must call restoreNoNotificationPatch');
    assert(source.includes('Main.screenshotUI'), 'extension.js must target Main.screenshotUI');
    assert(source.includes('Main.messageTray'), 'extension.js must pass Main.messageTray');
    print(undefined);
}

runTests();
