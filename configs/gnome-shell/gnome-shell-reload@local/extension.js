import Gio from 'gi://Gio';
import GLib from 'gi://GLib';
import Meta from 'gi://Meta';

import {Extension} from 'resource:///org/gnome/shell/extensions/extension.js';

const restartInterface = `
<node>
  <interface name="org.mtkstack.GnomeShellRestart">
    <method name="Restart"/>
  </interface>
</node>`;

export default class ShellRestartExtension extends Extension {
    /**
     * Export the restart method only in an X11 Shell.
     * Parameters: none.
     * Returns: undefined.
     */
    enable() {
        print('ShellRestartExtension.enable parameters=none');
        if (!Meta.is_wayland_compositor()) {
            this._restartObject = Gio.DBusExportedObject.wrapJSObject(restartInterface, this);
            this._restartObject.export(Gio.DBus.session, '/org/gnome/Shell/Restart');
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
        this._restartObject?.unexport();
        this._restartObject = null;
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
        Meta.restart(null, global.context);
        print(GLib.SOURCE_REMOVE);
        return GLib.SOURCE_REMOVE;
    }
}
