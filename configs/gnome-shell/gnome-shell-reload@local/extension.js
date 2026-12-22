import Gio from 'gi://Gio';
import GLib from 'gi://GLib';
import Meta from 'gi://Meta';

import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import {Extension} from 'resource:///org/gnome/shell/extensions/extension.js';

const stateKey = 'gnome-shell-reload-workspaces';

const restartInterface = `
<node>
  <interface name="org.mtkstack.GnomeShellRestart">
    <method name="Restart"/>
  </interface>
</node>`;

/**
 * Move every window to the active workspace and save where each one belongs.
 * While Mutter starts, each new frame of a window on another workspace makes it lower all
 * visible windows again, and on NVIDIA each of those requests waits for a display frame.
 * Dynamic workspaces are left alone because emptied ones would be removed.
 * Parameters: none.
 * Returns: the number of windows moved.
 */
function gatherWindows() {
    print('gatherWindows parameters=none');
    const active = global.workspace_manager.get_active_workspace();
    const away = Meta.prefs_get_dynamic_workspaces() ? [] : global.get_window_actors()
        .map(actor => actor.meta_window)
        .filter(win => !win.is_override_redirect() && !win.is_on_all_workspaces() &&
            !win.located_on_workspace(active));
    const saved = Object.fromEntries(away.map(win => [win.get_description(), win.get_workspace().index()]));
    global.set_runtime_state(stateKey, away.length ? new GLib.Variant('a{si}', saved) : null);
    for (const win of away)
        win.change_workspace(active);
    print(away.length);
    return away.length;
}

/**
 * Return the windows gathered before an in-place restart to their saved workspaces.
 * Parameters: none.
 * Returns: the number of windows returned.
 */
function restoreWindows() {
    print('restoreWindows parameters=none');
    const saved = global.get_runtime_state('a{si}', stateKey)?.deepUnpack() ?? {};
    global.set_runtime_state(stateKey, null);
    let restored = 0;
    // X11 can reuse window ids in a new session, so only a restart may use the saved ones.
    for (const actor of Meta.is_restart() ? global.get_window_actors() : []) {
        const win = actor.meta_window;
        const index = saved[win.get_description()];
        if (index !== undefined && index < global.workspace_manager.n_workspaces) {
            win.change_workspace_by_index(index, false);
            restored++;
        }
    }
    print(restored);
    return restored;
}

export default class ShellRestartExtension extends Extension {
    /**
     * Export the restart method only in an X11 Shell and finish a restart in progress.
     * Parameters: none.
     * Returns: undefined.
     */
    enable() {
        print('ShellRestartExtension.enable parameters=none');
        if (!Meta.is_wayland_compositor()) {
            this._restartObject = Gio.DBusExportedObject.wrapJSObject(restartInterface, this);
            this._restartObject.export(Gio.DBus.session, '/org/gnome/Shell/Restart');
            if (Main.layoutManager._startingUp) {
                this._startupSignal = Main.layoutManager.connect('startup-complete', () => {
                    print('startup-complete parameters=none');
                    this._disconnectStartup();
                    restoreWindows();
                    print(undefined);
                });
            } else {
                restoreWindows();
            }
        }
        print(undefined);
    }

    /**
     * Unexport the method and cancel any request that has not reached Mutter.
     * Parameters: none.
     * Returns: undefined.
     */
    disable() {
        print('ShellRestartExtension.disable parameters=none');
        if (this._restartSource) {
            GLib.Source.remove(this._restartSource);
            this._restartSource = 0;
        }
        this._disconnectStartup();
        this._restartObject?.unexport();
        this._restartObject = null;
        print(undefined);
    }

    /**
     * Stop waiting for Shell startup to complete.
     * Parameters: none.
     * Returns: undefined.
     */
    _disconnectStartup() {
        print('ShellRestartExtension._disconnectStartup parameters=none');
        if (this._startupSignal) {
            Main.layoutManager.disconnect(this._startupSignal);
            this._startupSignal = 0;
        }
        print(undefined);
    }

    /**
     * Acknowledge the request and schedule GNOME Shell's native in-place restart.
     * Parameters: parameters - empty D-Bus argument array; invocation - method request.
     * Returns: undefined, with the result returned through the invocation.
     */
    RestartAsync(parameters, invocation) {
        print(`ShellRestartExtension.RestartAsync parameters=${parameters} invocation=${invocation}`);
        if (!this._restartSource)
            this._restartSource = GLib.idle_add(GLib.PRIORITY_DEFAULT_IDLE, this._restart.bind(this));
        invocation.return_value(null);
        print(undefined);
    }

    /**
     * Restart through Mutter after the method reply is queued.
     * Parameters: none.
     * Returns: GLib.SOURCE_REMOVE to run only once.
     */
    _restart() {
        print('ShellRestartExtension._restart parameters=none');
        this._restartSource = 0;
        gatherWindows();
        Meta.restart(null, global.context);
        print(GLib.SOURCE_REMOVE);
        return GLib.SOURCE_REMOVE;
    }
}
