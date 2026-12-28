#!/usr/bin/env bash
set -euo pipefail

port="${1:-8080}"
bind_host="${2:-0.0.0.0}"
health_key_arg="${3:-fynora0011}"

if [[ "${EUID}" -ne 0 ]]; then
  echo "run as root: sudo bash install-remote.sh <port> <bind-host> [health-key]" >&2
  exit 1
fi

if ! [[ "$port" =~ ^[0-9]+$ ]] || (( port < 1 || port > 65535 )); then
  echo "invalid port: $port" >&2
  exit 1
fi

stage_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
service="fynora-api"
service_user="fynora"
install_dir="/opt/fynora-api"
data_dir="/var/lib/fynora-api"
env_file="/etc/fynora-api.env"
unit_path="/etc/systemd/system/fynora-api.service"

if ! getent group "$service_user" >/dev/null; then
  groupadd --system "$service_user"
fi

if ! id -u "$service_user" >/dev/null 2>&1; then
  useradd --system --gid "$service_user" --no-create-home --shell /usr/sbin/nologin "$service_user"
fi

read_env() {
  local key="$1"
  if [[ -f "$env_file" ]]; then
    sed -n "s/^${key}=//p" "$env_file" | tail -n 1
  fi
}

# Keep secrets and model overrides written on the server across reinstalls.
existing_openai_key="$(read_env OPENAI_API_KEY)"
existing_openai_base_url="$(read_env OPENAI_BASE_URL)"
existing_text_model="$(read_env OPENAI_TEXT_MODEL)"
existing_image_model="$(read_env OPENAI_IMAGE_MODEL)"
existing_api_token="$(read_env API_TOKEN)"

install -d -m 0755 -o root -g root "$install_dir"
install -m 0755 -o root -g root "$stage_dir/fynora-api" "$install_dir/fynora-api"
install -d -m 0750 -o "$service_user" -g "$service_user" "$data_dir"

umask 027
{
  printf 'HOST=%s\n' "$bind_host"
  printf 'PORT=%s\n' "$port"
  printf 'DATA_DIR=%s\n' "$data_dir"
  printf 'RUST_LOG=info\n'
  if [[ -n "$existing_openai_key" ]]; then
    printf 'OPENAI_API_KEY=%s\n' "$existing_openai_key"
  fi
  if [[ -n "$existing_openai_base_url" ]]; then
    printf 'OPENAI_BASE_URL=%s\n' "$existing_openai_base_url"
  fi
  if [[ -n "$existing_text_model" ]]; then
    printf 'OPENAI_TEXT_MODEL=%s\n' "$existing_text_model"
  fi
  if [[ -n "$existing_image_model" ]]; then
    printf 'OPENAI_IMAGE_MODEL=%s\n' "$existing_image_model"
  fi
  if [[ -n "$existing_api_token" ]]; then
    printf 'API_TOKEN=%s\n' "$existing_api_token"
  fi
} > "$env_file"
chown "root:${service_user}" "$env_file"

install -m 0644 -o root -g root "$stage_dir/fynora-api.service" "$unit_path"

systemctl daemon-reload
systemctl enable "$service" >/dev/null
systemctl restart "$service"

health_key="${existing_api_token:-$health_key_arg}"
health_url="http://127.0.0.1:${port}/fynora-api/health?key=${health_key}"
for _ in $(seq 1 20); do
  if curl -fsS --max-time 2 "$health_url" >/dev/null 2>&1; then
    echo "fynora-api is healthy on port ${port}"
    exit 0
  fi
  sleep 0.5
done

echo "fynora-api did not pass its health check" >&2
systemctl --no-pager --lines=30 status "$service" >&2 || true
exit 1
