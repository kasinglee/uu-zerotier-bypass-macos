#!/bin/sh
set -eu
[ "$(uname -s)" = Darwin ] || { echo 'macOS is required.' >&2; exit 1; }
[ "$(id -u)" = 0 ] || { echo 'Run: sudo ./scripts/install.sh' >&2; exit 1; }
repo_dir=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
config_path=${1:-"$repo_dir/config.json"}
[ -f "$config_path" ] || { echo 'Edit the config.json supplied with this repository first.' >&2; exit 1; }
# Prefer a concrete Apple interpreter; /usr/bin/python3 is an xcrun shim
# and can stop working after Xcode selection/license changes.
python_bin=''
for candidate in /Library/Developer/CommandLineTools/usr/bin/python3 /usr/bin/python3; do
    if [ -x "$candidate" ] && "$candidate" -c 'import ctypes, fcntl, json, plistlib' >/dev/null 2>&1; then
        python_bin="$candidate"
        break
    fi
done
[ -n "$python_bin" ] || { echo 'No working Apple Python 3 found. Install/repair Command Line Tools first.' >&2; exit 1; }
"$python_bin" "$repo_dir/filter.py" --config "$config_path" --check-config
"$python_bin" - "$config_path" <<'PY'
import json,sys
from pathlib import Path
c=json.loads(Path(sys.argv[1]).read_text())
if c['local_zerotier_ipv4']=='192.0.2.10':
    raise SystemExit('Replace the documentation example IP with this Mac\'s ZeroTier IP.')
if not Path(c['uu_app_path']).is_dir():
    raise SystemExit('UU app directory was not found.')
PY
label=local.uu-zerotier-isolation
app_dir='/Library/Application Support/UUZeroTierIsolation'
plist="/Library/LaunchDaemons/$label.plist"
if /bin/launchctl print "system/$label" >/dev/null 2>&1; then
    /bin/launchctl bootout "system/$label"
fi
/usr/bin/install -d -o root -g wheel -m 755 "$app_dir"
/usr/bin/install -d -o root -g wheel -m 700 '/Library/Logs/UUZeroTierIsolation'
/usr/bin/install -o root -g wheel -m 644 "$repo_dir/filter.py" "$app_dir/filter.py"
/usr/bin/install -o root -g wheel -m 600 "$config_path" "$app_dir/config.json"
"$python_bin" - "$plist" "$python_bin" <<'PY'
import plistlib,sys
from pathlib import Path
config={'Label':'local.uu-zerotier-isolation',
'ProgramArguments':[sys.argv[2],'/Library/Application Support/UUZeroTierIsolation/filter.py'],
'RunAtLoad':True,'KeepAlive':True,'ThrottleInterval':30,'ProcessType':'Background',
'Nice':10,'LowPriorityIO':True,'ExitTimeOut':15,'StandardOutPath':'/dev/null',
'StandardErrorPath':'/Library/Logs/UUZeroTierIsolation/launchd-error.log'}
Path(sys.argv[1]).write_bytes(plistlib.dumps(config))
PY
/usr/sbin/chown root:wheel "$plist"
/bin/chmod 644 "$plist"
/usr/bin/plutil -lint "$plist"
/bin/launchctl enable "system/$label"
/bin/launchctl bootstrap system "$plist"
echo 'Installed and enabled at boot. Check: sudo ./scripts/control.sh status'
