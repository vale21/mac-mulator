#!/bin/sh
#
# Uninstalls MacMulator Tools for macOS. Uninstall.pkg on the MacMulator Tools disc runs it as its postinstall script;
# it is also installed in the guest, to run as:
#   sudo "/Library/Application Support/MacMulator Tools/uninstall.sh"

if [ "$(id -u)" -ne 0 ]; then
    echo "Uninstalling MacMulator Tools needs the password of an administrator."
    exec sudo /bin/sh "$0" "$@"
fi

GUI_USER=$(stat -f%Su /dev/console)
if [ "$GUI_USER" != "root" ]; then
    /bin/launchctl bootout "gui/$(id -u "$GUI_USER")/com.redhat.spice.vdagent" 2>/dev/null
    /bin/launchctl bootout "gui/$(id -u "$GUI_USER")/it.valedev.MacMulator.tools.battery" 2>/dev/null
    /bin/launchctl bootout "gui/$(id -u "$GUI_USER")/it.valedev.MacMulator.tools.sensorsmenu" 2>/dev/null
    # The preferences that MacMulator Battery set for RenderBox (battery/RenderBoxDefaults.swift)
    if [ "$(sudo -u "$GUI_USER" defaults read it.valedev.MacMulator.tools.battery SetRenderBoxDefaults 2>/dev/null)" = 1 ]; then
        sudo -u "$GUI_USER" defaults delete -g RBAllowDebuggingDefaults 2>/dev/null
        sudo -u "$GUI_USER" defaults delete -g RBUseBinaryArchive 2>/dev/null
        sudo -u "$GUI_USER" defaults delete it.valedev.MacMulator.tools.battery SetRenderBoxDefaults 2>/dev/null
    fi
fi
/bin/launchctl bootout system/com.redhat.spice.vdagentd 2>/dev/null
/bin/launchctl bootout system/it.valedev.MacMulator.tools.agent 2>/dev/null
/bin/launchctl bootout system/it.valedev.MacMulator.tools.sensors 2>/dev/null

rm -f /usr/local/bin/spice-vdagent /usr/local/bin/spice-vdagentd /usr/local/bin/macmulator-sensors /var/run/macmulator-host-sensors \
    /Library/LaunchAgents/it.valedev.MacMulator.tools.battery.plist /Library/LaunchAgents/it.valedev.MacMulator.tools.sensorsmenu.plist \
    /Library/LaunchAgents/com.redhat.spice.vdagent.plist /Library/LaunchDaemons/com.redhat.spice.vdagentd.plist \
    /Library/LaunchDaemons/it.valedev.MacMulator.tools.agent.plist /Library/LaunchDaemons/it.valedev.MacMulator.tools.sensors.plist \
    /var/log/spice-vdagentd.stderr.log /var/log/spice-vdagentd.stdout.log /var/run/spice-vdagent-sock
rm -rf "/Library/Application Support/MacMulator Tools" "/Applications/MacMulator Tools.app"
/usr/sbin/pkgutil --forget it.valedev.MacMulator.tools >/dev/null 2>&1
/usr/sbin/pkgutil --forget com.redhat.spice.vdagent >/dev/null 2>&1
/usr/sbin/pkgutil --forget it.valedev.MacMulator.tools.uninstall >/dev/null 2>&1

echo "MacMulator Tools have been uninstalled."
