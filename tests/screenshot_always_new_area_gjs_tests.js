import Gio from 'gi://Gio';

const [patchPath, extPath] = ARGV;
const patchUrl = Gio.File.new_for_path(patchPath).get_uri();
const {applyAlwaysNewAreaPatch, restoreAlwaysNewAreaPatch} = await import(patchUrl);

const CURSORS = {
    CROSSHAIR: 'CROSSHAIR',
    MOVE_OR_RESIZE_WINDOW: 'MOVE_OR_RESIZE_WINDOW',
    NW_RESIZE: 'NW_RESIZE',
    WEST_RESIZE: 'WEST_RESIZE',
};

/**
 * Create a fake corner handle widget tracking visibility.
 * Parameters: none.
 * Returns: handle object with visible state and hide method.
 */
function makeHandle() {
    print('makeHandle parameters=none');
    const handle = {
        visible: true,
        hide() {
            print('handle.hide parameters=none');
            this.visible = false;
            print(undefined);
        },
    };
    print(handle);
    return handle;
}

class FakeAreaSelector {
    /**
     * Initialize a fake UIAreaSelector mirroring GNOME Shell 46 geometry and handles.
     * Parameters: none.
     * Returns: none.
     */
    constructor() {
        print('FakeAreaSelector.constructor parameters=none');
        this._startX = 100;
        this._startY = 100;
        this._lastX = 299;
        this._lastY = 299;
        this.mapped = false;
        this._topLeftHandle = makeHandle();
        this._topRightHandle = makeHandle();
        this._bottomLeftHandle = makeHandle();
        this._bottomRightHandle = makeHandle();
        this.lastAction = null;
        print(undefined);
    }

    /**
     * Return current selection [x, y, width, height].
     * Parameters: none.
     * Returns: four-element geometry array.
     */
    getGeometry() {
        print('FakeAreaSelector.getGeometry parameters=none');
        const leftX = Math.min(this._startX, this._lastX);
        const topY = Math.min(this._startY, this._lastY);
        const rightX = Math.max(this._startX, this._lastX);
        const bottomY = Math.max(this._startY, this._lastY);
        const result = [leftX, topY, rightX - leftX + 1, bottomY - topY + 1];
        print(result);
        return result;
    }

    /**
     * Mirror GNOME Shell 46 cursor classification for corners, edges, interior, and exterior.
     * Parameters: cursorX - pointer X coordinate; cursorY - pointer Y coordinate.
     * Returns: cursor identifier string.
     */
    _computeCursorType(cursorX, cursorY) {
        print(`FakeAreaSelector._computeCursorType cursorX=${cursorX} cursorY=${cursorY}`);
        const [leftX, topY, width, height] = this.getGeometry();
        const rightX = leftX + width - 1;
        const bottomY = topY + height - 1;
        let result = CURSORS.CROSSHAIR;
        if (cursorX === leftX && cursorY === topY)
            result = CURSORS.NW_RESIZE;
        else if (cursorX === leftX && cursorY >= topY && cursorY <= bottomY)
            result = CURSORS.WEST_RESIZE;
        else if (cursorX > leftX && cursorX < rightX && cursorY > topY && cursorY < bottomY)
            result = CURSORS.MOVE_OR_RESIZE_WINDOW;
        print(result);
        return result;
    }

    /**
     * Simulate pressing and dragging from (x1, y1) to (x2, y2).
     * Parameters: x1 - press X; y1 - press Y; x2 - release X; y2 - release Y.
     * Returns: resulting geometry array.
     */
    simulateDrag(x1, y1, x2, y2) {
        print(`FakeAreaSelector.simulateDrag x1=${x1} y1=${y1} x2=${x2} y2=${y2}`);
        const cursor = this._computeCursorType(x1, y1);
        if (cursor === CURSORS.CROSSHAIR) {
            this.lastAction = 'new';
            this._startX = x1;
            this._startY = y1;
            this._lastX = x2;
            this._lastY = y2;
        } else if (cursor === CURSORS.MOVE_OR_RESIZE_WINDOW) {
            this.lastAction = 'move';
            const dx = x2 - x1;
            const dy = y2 - y1;
            this._startX += dx;
            this._startY += dy;
            this._lastX += dx;
            this._lastY += dy;
        } else {
            this.lastAction = 'resize';
            this._startX = x2;
            this._startY = y2;
        }
        const geom = this.getGeometry();
        print(geom);
        return geom;
    }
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
 * Exercise stock, patched, and restored selector behavior.
 * Parameters: none.
 * Returns: undefined.
 */
function runTests() {
    print('runTests parameters=none');
    const selector = new FakeAreaSelector();
    assert(selector._computeCursorType(150, 150) === CURSORS.MOVE_OR_RESIZE_WINDOW, 'stock interior cursor should move');
    assert(selector._computeCursorType(100, 100) === CURSORS.NW_RESIZE, 'stock corner cursor should resize');

    const state = applyAlwaysNewAreaPatch(selector, CURSORS.CROSSHAIR);
    assert(selector._computeCursorType(150, 150) === CURSORS.CROSSHAIR, 'patched interior cursor must be CROSSHAIR');
    assert(selector._computeCursorType(100, 100) === CURSORS.CROSSHAIR, 'patched corner cursor must be CROSSHAIR');
    assert(selector._computeCursorType(100, 150) === CURSORS.CROSSHAIR, 'patched edge cursor must be CROSSHAIR');
    assert(selector._computeCursorType(20, 20) === CURSORS.CROSSHAIR, 'patched outside cursor must be CROSSHAIR');
    assert(!selector._topLeftHandle.visible && !selector._topRightHandle.visible &&
        !selector._bottomLeftHandle.visible && !selector._bottomRightHandle.visible,
        'patched corner handles must be hidden');

    const insideDrag = selector.simulateDrag(150, 150, 180, 190);
    assert(selector.lastAction === 'new', 'dragging inside existing selection must start a new selection');
    assert(insideDrag.join(',') === '150,150,31,41', `expected new selection 150,150,31,41 got ${insideDrag}`);

    const cornerDrag = selector.simulateDrag(150, 150, 170, 175);
    assert(selector.lastAction === 'new', 'dragging from corner must start a new selection');
    assert(cornerDrag.join(',') === '150,150,21,26', `expected new selection 150,150,21,26 got ${cornerDrag}`);

    restoreAlwaysNewAreaPatch(state);
    assert(!Object.prototype.hasOwnProperty.call(selector, '_computeCursorType'),
        'restored selector should remove own _computeCursorType override');
    assert(selector._computeCursorType(160, 160) === CURSORS.MOVE_OR_RESIZE_WINDOW,
        'restored selector should regain stock interior move cursor');
    assert(selector._topLeftHandle.visible && selector._topRightHandle.visible &&
        selector._bottomLeftHandle.visible && selector._bottomRightHandle.visible,
        'restored corner handles must regain visibility');

    const [ok, bytes] = Gio.File.new_for_path(extPath).load_contents(null);
    assert(ok, 'extension.js must be readable');
    const source = new TextDecoder().decode(bytes);
    assert(source.includes('applyAlwaysNewAreaPatch'), 'extension.js must call applyAlwaysNewAreaPatch');
    assert(source.includes('restoreAlwaysNewAreaPatch'), 'extension.js must call restoreAlwaysNewAreaPatch');
    assert(source.includes('Main.screenshotUI'), 'extension.js must target Main.screenshotUI');
    print(undefined);
}

runTests();
