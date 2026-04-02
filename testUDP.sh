# UDP CLI entrypoint: delegates to testUDP.ps1 (PowerShell) or testUDP.mjs (Node) if present.
#
# Example usage:
#   testUDP newApp <name> [ip[:port]] [ip2[:port]] ... [--] [msg1] [msg2] ...
#   testUDP setIP <name> <ip[:port]> [ip2[:port]] ...
#   testUDP addIP <name> <ip[:port]> [ip2[:port]] ...
#   testUDP removeIP <name> <ip> [ip2] ...
#   testUDP list [name]
#   testUDP send <name> [msg] [--once <ip[:port]>]

set -e
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
CONFIG_DIR="$SCRIPT_DIR"
export UDP_CONFIG_DIR="${UDP_CONFIG_DIR:-$CONFIG_DIR}"

# Prefer Node (cross-platform); fall back to PowerShell on Windows
if [ -f "$SCRIPT_DIR/testUDP.mjs" ] && command -v node >/dev/null 2>&1; then
	exec node "$SCRIPT_DIR/testUDP.mjs" "$@"
elif command -v pwsh >/dev/null 2>&1; then
	exec pwsh -NoProfile -File "$SCRIPT_DIR/testUDP.ps1" "$@"
elif command -v powershell >/dev/null 2>&1; then
	exec powershell -NoProfile -File "$SCRIPT_DIR/testUDP.ps1" "$@"
else
	echo "testUDP: need Node (node) or PowerShell (pwsh/powershell)" >&2
	exit 1
fi
