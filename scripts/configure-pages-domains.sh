#!/usr/bin/env bash
set -euo pipefail

: "${CLOUDFLARE_API_TOKEN:?CLOUDFLARE_API_TOKEN is required}"
: "${CLOUDFLARE_ACCOUNT_ID:?CLOUDFLARE_ACCOUNT_ID is required}"
: "${CLOUDFLARE_ZONE_ID:?CLOUDFLARE_ZONE_ID for infortts.site is required}"

api() {
  local method="$1" path="$2" body="${3:-}"
  if [[ -n "$body" ]]; then
    curl --fail-with-body --silent --show-error --request "$method" \
      "https://api.cloudflare.com/client/v4${path}" \
      --header "Authorization: Bearer ${CLOUDFLARE_API_TOKEN}" \
      --header "Content-Type: application/json" --data "$body"
  else
    curl --fail-with-body --silent --show-error --request "$method" \
      "https://api.cloudflare.com/client/v4${path}" \
      --header "Authorization: Bearer ${CLOUDFLARE_API_TOKEN}"
  fi
}

ensure_domain() {
  local project="$1" hostname="$2" zone_id="$3"
  local target="${project}.pages.dev"
  local domain_path="/accounts/${CLOUDFLARE_ACCOUNT_ID}/pages/projects/${project}/domains"
  local domain_list record_list record_ids record_id

  domain_list="$(api GET "$domain_path")"
  if ! jq -e --arg hostname "$hostname" 'any(.result[]; .name == $hostname)' <<<"$domain_list" >/dev/null; then
    api POST "$domain_path" "{\"name\":\"${hostname}\"}" >/dev/null
  fi

  record_list="$(api GET "/zones/${zone_id}/dns_records?name=${hostname}")"
  if jq -e --arg target "$target" 'any(.result[]; .type == "CNAME" and .content == $target)' <<<"$record_list" >/dev/null; then
    return
  fi

  record_ids="$(jq -r '.result[] | select(.type == "A" or .type == "AAAA" or .type == "CNAME") | .id' <<<"$record_list")"
  while IFS= read -r record_id; do
    [[ -n "$record_id" ]] || continue
    api DELETE "/zones/${zone_id}/dns_records/${record_id}" >/dev/null
  done <<<"$record_ids"

  api POST "/zones/${zone_id}/dns_records" \
    "{\"type\":\"CNAME\",\"name\":\"${hostname}\",\"content\":\"${target}\",\"ttl\":1,\"proxied\":true}" >/dev/null
}

ensure_domain care4u-public care4u.infortts.site "$CLOUDFLARE_ZONE_ID"
ensure_domain care4u-console console.care4u.infortts.site "$CLOUDFLARE_ZONE_ID"
ensure_domain care4u-console client.care4u.infortts.site "$CLOUDFLARE_ZONE_ID"

# Preserve the existing .com entry points while moving the interactive app to the console host.
if [[ -n "${CLOUDFLARE_COM_ZONE_ID:-}" ]]; then
  ensure_domain care4u-public care4u.infortts.com "$CLOUDFLARE_COM_ZONE_ID"
  ensure_domain care4u-console client.care4u.infortts.com "$CLOUDFLARE_COM_ZONE_ID"
fi
