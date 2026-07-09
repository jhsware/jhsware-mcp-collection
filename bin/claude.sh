#!/usr/bin/env bash
set -e

# Enable job control (required for 'fg' in scripts)
set -m

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Repo root: the script may live in the repo root or in bin/
if [ -f "$SCRIPT_DIR/pubspec.yaml" ]; then
  REPO_DIR="$SCRIPT_DIR"
else
  REPO_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
fi

# teltonika_mcp connection.
# Values may come from the environment or the matching CLI flags below.
TELTONIKA_HOST=${TELTONIKA_HOST:-""}
TELTONIKA_USERNAME=${TELTONIKA_USERNAME:-""}
TELTONIKA_PASSWORD=${TELTONIKA_PASSWORD:-""}
TELTONIKA_API_VERSION=${TELTONIKA_API_VERSION:-""}
TELTONIKA_INSECURE_TLS=${TELTONIKA_INSECURE_TLS:-""}
TELTONIKA_BACKUP_SECRET=${TELTONIKA_BACKUP_SECRET:-""}
TELTONIKA_BACKUP_ROOT=${TELTONIKA_BACKUP_ROOT:-""}

SERVERS=""

# Default to production mode (installed binaries)
DEV_MODE=false

__help_text__=$(cat <<EOF
MCP Collection - Claude Desktop Launcher
========================================

Usage: $0 <servers> [options]

Servers (comma-separated):
  teltonika   Teltonika TCR100 LTE router management (RutOS REST API)
  netquality  Internet connectivity quality & stability probes (no config needed)
  unifi       UniFi network management (placeholder)
  all         Enable all servers

Options:
  --help                    Show this help message
  --development             Use dart run with workspace sources (for development)
                            Production mode expects installed binaries on PATH:
                            teltonika-mcp, netquality-mcp, unifi-mcp

teltonika connection (for the teltonika server):
  --host=IP                 Router LAN-side management IP
  --username=USER           RutOS user (default on device: admin)
  --password=PASSWORD       RutOS password (prefer the env var)
  --insecure-tls            Accept the self-signed certificate presented by the router
  --api-version=VERSION     Pin the /api/<version> prefix (default: v1)
  --backup-secret=SECRET    Passphrase for save-state/restore-state encryption
  --backup-root=PATH        Restrict save-state/restore-state paths to a directory

  Env fallbacks: TELTONIKA_HOST, TELTONIKA_USERNAME, TELTONIKA_PASSWORD,
  TELTONIKA_API_VERSION, TELTONIKA_INSECURE_TLS, TELTONIKA_BACKUP_SECRET,
  TELTONIKA_BACKUP_ROOT.

netquality configuration:
  Needs no configuration. Any NETQUALITY_* environment variables set when
  launching this script (NETQUALITY_DOWNLOAD_URL, NETQUALITY_DOH,
  NETQUALITY_LATENCY_TARGETS, ...) are forwarded to the server.

Examples:
  # Launch with all servers
  TELTONIKA_PASSWORD=... $0 all --host=192.168.1.1 --username=admin

  # netquality only (zero config)
  $0 netquality

  # teltonika only, credentials from the environment
  TELTONIKA_PASSWORD=... $0 teltonika --host=192.168.1.1 --insecure-tls

  # Development mode (dart run from workspace sources)
  $0 --development teltonika,netquality --host=192.168.1.1
EOF
)

# Parse arguments

while [[ $# -gt 0 ]]; do
  case $1 in
    --help|-h)
      echo "$__help_text__"
      exit 0
      ;;
    --development|--dev)
      DEV_MODE=true
      shift
      ;;
    --host=*)
      TELTONIKA_HOST="${1#*=}"
      shift
      ;;
    --username=*)
      TELTONIKA_USERNAME="${1#*=}"
      shift
      ;;
    --password=*)
      TELTONIKA_PASSWORD="${1#*=}"
      shift
      ;;
    --insecure-tls)
      TELTONIKA_INSECURE_TLS="true"
      shift
      ;;
    --api-version=*)
      TELTONIKA_API_VERSION="${1#*=}"
      shift
      ;;
    --backup-secret=*)
      TELTONIKA_BACKUP_SECRET="${1#*=}"
      shift
      ;;
    --backup-root=*)
      TELTONIKA_BACKUP_ROOT="${1#*=}"
      shift
      ;;
    --*)
      echo "Unknown option: $1" >&2
      exit 1
      ;;
    *)
      if [ -z "$SERVERS" ]; then
        SERVERS="$1"
      else
        echo "Unknown positional argument: $1" >&2
        exit 1
      fi
      shift
      ;;
  esac
done

if [ -z "$SERVERS" ]; then
  echo "$__help_text__"
  exit 0
fi

# Detect OS and set paths accordingly
case "$(uname -s)" in
  Darwin)
    PATH_TO_CLAUDE="$HOME/Library/Application Support/Claude"
    CLAUDE_BIN="/Applications/Claude.app/Contents/MacOS/Claude"
    ;;
  Linux)
    PATH_TO_CLAUDE="${XDG_CONFIG_HOME:-$HOME/.config}/Claude"
    CLAUDE_BIN="claude"
    ;;
  *)
    echo "Unsupported operating system: $(uname -s)" >&2
    exit 1
    ;;
esac

if [ ! -d "$PATH_TO_CLAUDE" ]; then
  echo "Claude Application Support directory not found at: $PATH_TO_CLAUDE" >&2
  echo "Please start the Claude app once manually and retry." >&2
  exit 1
fi

# Backup existing config
if [ -f "$PATH_TO_CLAUDE/claude_desktop_config.json" ]; then
  cp -f "$PATH_TO_CLAUDE/claude_desktop_config.json" "$PATH_TO_CLAUDE/claude_desktop_config.json.mcp-collection.bak"
fi

# Output server command configuration based on mode
# Usage: output_server_cmd <binary_name> <package_dir> <dart_source> [env_json] [args...]
# If env_json is "null", no env block is added
output_server_cmd() {
  local binary_name="$1"
  local package_dir="$2"
  local dart_source="$3"
  local env_json="$4"
  shift 4
  local extra_args=("$@")

  if [ "$DEV_MODE" = true ]; then
    # Development mode: use dart run against the workspace sources
    echo '      "command": "dart",'
    echo '      "args": ['
    echo '        "run",'
    echo "        \"$REPO_DIR/packages/$package_dir/bin/$dart_source\""
    for arg in "${extra_args[@]}"; do
      echo "        ,\"$arg\""
    done
    echo '      ]'
  else
    # Production mode: use installed binary (found via system PATH)
    echo "      \"command\": \"$binary_name\","
    echo '      "args": ['
    local first_arg=true
    for arg in "${extra_args[@]}"; do
      if [ "$first_arg" = true ]; then
        echo "        \"$arg\""
        first_arg=false
      else
        echo "        ,\"$arg\""
      fi
    done
    echo '      ]'
  fi

  # Add env block if provided
  if [ "$env_json" != "null" ] && [ -n "$env_json" ]; then
    echo "      ,$env_json"
  fi
}

# Join "key": "value" pairs into an env JSON block, or "null" if empty
join_env_pairs() {
  local joined=""
  local pair
  for pair in "$@"; do
    if [ -z "$joined" ]; then
      joined="$pair"
    else
      joined="$joined, $pair"
    fi
  done
  if [ -z "$joined" ]; then
    echo "null"
  else
    echo "\"env\": { $joined }"
  fi
}

# Build env JSON for the teltonika server (credentials are passed via env,
# never embedded in the args array)
build_teltonika_env() {
  local pairs=()
  if [ -n "$TELTONIKA_HOST" ]; then pairs+=("\"TELTONIKA_HOST\": \"$TELTONIKA_HOST\""); fi
  if [ -n "$TELTONIKA_USERNAME" ]; then pairs+=("\"TELTONIKA_USERNAME\": \"$TELTONIKA_USERNAME\""); fi
  if [ -n "$TELTONIKA_PASSWORD" ]; then pairs+=("\"TELTONIKA_PASSWORD\": \"$TELTONIKA_PASSWORD\""); fi
  if [ -n "$TELTONIKA_API_VERSION" ]; then pairs+=("\"TELTONIKA_API_VERSION\": \"$TELTONIKA_API_VERSION\""); fi
  if [ -n "$TELTONIKA_INSECURE_TLS" ]; then pairs+=("\"TELTONIKA_INSECURE_TLS\": \"$TELTONIKA_INSECURE_TLS\""); fi
  if [ -n "$TELTONIKA_BACKUP_SECRET" ]; then pairs+=("\"TELTONIKA_BACKUP_SECRET\": \"$TELTONIKA_BACKUP_SECRET\""); fi
  if [ -n "$TELTONIKA_BACKUP_ROOT" ]; then pairs+=("\"TELTONIKA_BACKUP_ROOT\": \"$TELTONIKA_BACKUP_ROOT\""); fi
  join_env_pairs "${pairs[@]}"
}

# Build env JSON for the netquality server (forwards any NETQUALITY_* vars
# set in the launching environment)
build_netquality_env() {
  local pairs=()
  local var
  for var in $(compgen -A variable | grep '^NETQUALITY_' || true); do
    pairs+=("\"$var\": \"${!var}\"")
  done
  join_env_pairs "${pairs[@]}"
}

# Build MCP servers configuration
build_mcp_config() {
  local servers="$1"

  # Start JSON
  echo '{'
  echo '  "mcpServers": {'

  local first=true

  # Check for 'all' keyword
  if [[ "$servers" == *"all"* ]]; then
    servers="teltonika,netquality,unifi"
  fi

  # Teltonika TCR100 Server
  if [[ "$servers" == *"teltonika"* ]]; then
    if [ "$first" != true ]; then echo ','; fi
    first=false

    echo '    "teltonika-mcp": {'
    output_server_cmd "teltonika-mcp" "teltonika_mcp" "teltonika_mcp.dart" "$(build_teltonika_env)"
    echo '    }'
  fi

  # NetQuality Server
  if [[ "$servers" == *"netquality"* ]]; then
    if [ "$first" != true ]; then echo ','; fi
    first=false

    echo '    "netquality-mcp": {'
    output_server_cmd "netquality-mcp" "netquality_mcp" "netquality_mcp.dart" "$(build_netquality_env)"
    echo '    }'
  fi

  # UniFi Server (placeholder)
  if [[ "$servers" == *"unifi"* ]]; then
    if [ "$first" != true ]; then echo ','; fi
    first=false

    echo '    "unifi-mcp": {'
    output_server_cmd "unifi-mcp" "unifi_mcp" "unifi_mcp.dart" "null"
    echo '    }'
  fi

  echo '  }'
  echo '}'
}

# Generate and write config
if [ "$DEV_MODE" = true ]; then
  echo "Configuring Claude Desktop with MCP servers (DEVELOPMENT MODE): $SERVERS"
else
  echo "Configuring Claude Desktop with MCP servers: $SERVERS"
fi

# teltonika needs host + credentials to start
if [[ "$SERVERS" == *"teltonika"* ]] || [[ "$SERVERS" == *"all"* ]]; then
  echo "Teltonika host: ${TELTONIKA_HOST:-<not set>}"
  if [ -z "$TELTONIKA_HOST" ] || [ -z "$TELTONIKA_USERNAME" ] || [ -z "$TELTONIKA_PASSWORD" ]; then
    echo ""
    echo "Warning: teltonika is missing connection settings and will exit at startup." >&2
    echo "  Provide --host=IP --username=USER and a password:" >&2
    echo "    export TELTONIKA_PASSWORD=...   (or --password=...)" >&2
  fi
fi

build_mcp_config "$SERVERS" > "$PATH_TO_CLAUDE/claude_desktop_config.json"

echo ""
echo "Configuration written to: $PATH_TO_CLAUDE/claude_desktop_config.json"
echo ""
# Print the generated config, redacting secrets.
sed -E \
  -e 's/("TELTONIKA_PASSWORD": ")[^"]*"/\1***redacted***"/' \
  -e 's/("TELTONIKA_BACKUP_SECRET": ")[^"]*"/\1***redacted***"/' \
  "$PATH_TO_CLAUDE/claude_desktop_config.json"
echo ""

# Run Claude
echo "Starting Claude..."
"$CLAUDE_BIN" 2>/dev/null &

sleep 10

echo ""
echo "Claude started. Restoring claude_desktop_config.json to previous state"
if [ -f "$PATH_TO_CLAUDE/claude_desktop_config.json.mcp-collection.bak" ]; then
  cp -f "$PATH_TO_CLAUDE/claude_desktop_config.json.mcp-collection.bak" "$PATH_TO_CLAUDE/claude_desktop_config.json"
else
  rm -f "$PATH_TO_CLAUDE/claude_desktop_config.json"
fi

echo ""
echo "Previous configuration restored at: '$PATH_TO_CLAUDE/claude_desktop_config.json'"
echo ""

# Bring Claude to the foreground
# Using '|| true' prevents 'set -e' from killing the script
# if the process finishes right as you foreground it.
fg %1 || true
