#!/bin/sh
# Installs and manages PicoBiner in the user session: ~/Applications and a LaunchAgent, no root.
set -eu
cd "$(dirname "$0")/.."
[ "$(uname -s)" = Darwin ] || { echo "picobiner.sh: macOS only" >&2; exit 2; }

label=io.github.pidmitrius.picobiner
domain=gui/$(id -u)
service=$domain/$label
app=$HOME/Applications/PicoBiner.app
agent=$HOME/Library/LaunchAgents/$label.plist
config=$HOME/.config/picobiner/config.json
log=$HOME/Library/Logs/PicoBiner.log
stamp=$(date +%Y%m%d-%H%M%S)

usage() {
  cat >&2 <<'USAGE'
usage: scripts/picobiner.sh COMMAND
  place      install build/PicoBiner.app and the LaunchAgent; the service must be disabled
  check      check permissions, configuration and state without intercepting events
  enable     enable the service (after granting permissions)
  disable    stop the service and disable autostart
  status     service state and the end of the log
  debug N    diagnostics for N seconds in this terminal instead of the service
  rollback   restore the previous PicoBiner.app; the service must be disabled
USAGE
  exit 2
}

die() { echo "picobiner.sh: $*" >&2; exit 1; }
loaded() { launchctl print "$service" >/dev/null 2>&1; }
running() { launchctl print "$service" 2>/dev/null | grep -q '^[[:space:]]*pid = '; }
need_stopped() { ! loaded || die "the service is loaded; run first: scripts/picobiner.sh disable"; }
need_app() { [ -x "$app/Contents/MacOS/PicoBiner" ] || die "$app is not installed; run: scripts/picobiner.sh place"; }
in_terminal() {
  tty -s || die "an interactive terminal is required"
  open -n -W --stdout "$(tty)" --stderr "$(tty)" "$app" --args "$@"
}
wait_stopped() {
  i=0
  while running; do
    i=$((i + 1))
    [ $i -le 50 ] || die "the service did not stop within 5 s"
    sleep 0.1
  done
}

place() {
  [ -d build/PicoBiner.app ] || die "no build/PicoBiner.app; run: scripts/build.sh"
  codesign --verify --strict build/PicoBiner.app
  config_dir=$(dirname "$config")
  [ ! -L "$config_dir" ] || die "$config_dir is a symlink; not creating the configuration through it"
  [ ! -e "$config_dir" ] || [ -d "$config_dir" ] || die "$config_dir is not a directory"
  need_stopped
  # A LaunchAgent with RunAtLoad would start at the next login; only enable allows it to start.
  launchctl disable "$service" || die "launchctl disable $service failed; installation aborted"
  mkdir -p "$HOME/Applications" "$HOME/Library/LaunchAgents"
  # Modes 700/600 apply only to what is created here; an existing directory and file are left as they are.
  [ -d "$config_dir" ] || mkdir -p -m 700 "$config_dir"
  if [ -e "$app" ]; then
    mv "$app" "$app.prev-$stamp"
    echo "previous bundle: $app.prev-$stamp"
  fi
  ditto build/PicoBiner.app "$app"
  echo "installed: $app"

  # An existing file or symlink is not read: it may be a FIFO or another user's file.
  if [ -e "$config" ] || [ -L "$config" ]; then
    echo "configuration: $config exists, left unchanged"
  else
    install -m 600 config.json "$config"
    echo "configuration: config.json copied to $config (600)"
  fi

  tmp=$(mktemp)
  cat >"$tmp" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>Label</key>
	<string>$label</string>
	<key>ProgramArguments</key>
	<array>
		<string>$app/Contents/MacOS/PicoBiner</string>
	</array>
	<key>RunAtLoad</key>
	<true/>
	<key>KeepAlive</key>
	<dict>
		<key>Crashed</key>
		<true/>
	</dict>
	<key>ProcessType</key>
	<string>Interactive</string>
	<key>LimitLoadToSessionType</key>
	<string>Aqua</string>
	<key>StandardOutPath</key>
	<string>$log</string>
	<key>StandardErrorPath</key>
	<string>$log</string>
</dict>
</plist>
PLIST
  plutil -lint "$tmp" >/dev/null
  if [ -e "$agent" ] && ! cmp -s "$tmp" "$agent"; then
    mv "$agent" "$agent.prev-$stamp"
    echo "previous LaunchAgent: $agent.prev-$stamp"
  fi
  mv "$tmp" "$agent"
  chmod 644 "$agent"
  echo "LaunchAgent: $agent (autostart disabled until enable)"
  echo "Next: quit Karabiner-Elements; grant $app Accessibility and Input Monitoring"
  echo "(again after every ad-hoc signature change); scripts/picobiner.sh check; scripts/picobiner.sh enable"
}

enable() {
  need_app
  [ -e "$agent" ] || die "no $agent; run: scripts/picobiner.sh place"
  if pgrep -if karabiner >/dev/null; then
    echo "warning: Karabiner-Elements processes are running; with an active profile the rules apply twice" >&2
  fi
  launchctl enable "$service"
  if loaded; then
    launchctl kickstart -k "$service"
  else
    launchctl bootstrap "$domain" "$agent"
  fi
  sleep 2
  status
  running || die "the service is not running; see the log above; to disable: scripts/picobiner.sh disable"
}

disable() {
  if loaded; then
    launchctl bootout "$service"
    echo "service stopped"
  fi
  launchctl disable "$service"
  echo "autostart disabled"
}

status() {
  if ! loaded; then
    echo "service: not loaded"
  elif running; then
    echo "service: running, $(launchctl print "$service" | grep -m1 '^[[:space:]]*pid = ' | tr -d '[:space:]')"
  else
    echo "service: loaded, not running; $(launchctl print "$service" | grep -m1 'last exit code' | sed 's/^[[:space:]]*//')"
  fi
  [ -e "$log" ] && { echo "log $log:"; tail -n 15 "$log"; } || true
}

# Interrupts this user's diagnostic instance if it is still running and waits for it to exit.
stop_debug() {
  pkill -INT -u "$(id -u)" -x PicoBiner 2>/dev/null || true
  i=0
  while pgrep -u "$(id -u)" -x PicoBiner >/dev/null; do
    i=$((i + 1))
    [ $i -le 50 ] || { echo "picobiner.sh: diagnostics did not exit within 5 s; the service was not resumed" >&2; return 1; }
    sleep 0.1
  done
}

debug() {
  need_app
  case ${1:-} in ''|*[!0-9]*) usage ;; esac
  [ "$1" -ge 1 ] && [ "$1" -le 600 ] || die "duration must be 1 to 600 seconds"
  tty -s || die "an interactive terminal is required"
  if running; then
    # The service resumes on any exit, including when the terminal is closed.
    trap 'stop_debug && launchctl kickstart "$service" && echo "service resumed"' EXIT
    trap 'exit 129' HUP
    trap 'exit 143' TERM
    launchctl kill TERM "$service"
    wait_stopped
    echo "service paused for diagnostics"
  fi
  # Ctrl+C ends diagnostics normally: the handler restores Caps Lock before the service starts.
  trap 'pkill -INT -u "$(id -u)" -x PicoBiner || true' INT
  in_terminal --debug "$1"
}

rollback() {
  need_stopped
  prev=$(ls -d "$app".prev-* 2>/dev/null | sort | tail -n 1)
  [ -n "$prev" ] || die "no saved previous bundle"
  if [ -e "$app" ]; then
    mv "$app" "$app.rolledback-$stamp" || die "the current bundle was not saved; rollback aborted"
    echo "current bundle: $app.rolledback-$stamp"
  fi
  [ ! -e "$app" ] || die "$app is taken; rollback aborted"
  mv "$prev" "$app"
  echo "restored: $prev → $app; grant permissions again, then scripts/picobiner.sh enable"
}

[ $# -ge 1 ] || usage
command=$1
shift
case $command in
  place) [ $# -eq 0 ] || usage; place ;;
  check) [ $# -eq 0 ] || usage; need_app; status; in_terminal --check ;;
  enable) [ $# -eq 0 ] || usage; enable ;;
  disable) [ $# -eq 0 ] || usage; disable ;;
  status) [ $# -eq 0 ] || usage; status ;;
  debug) [ $# -eq 1 ] || usage; debug "$1" ;;
  rollback) [ $# -eq 0 ] || usage; rollback ;;
  *) usage ;;
esac
