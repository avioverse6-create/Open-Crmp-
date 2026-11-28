#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="$ROOT/assets/textures/imported"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$OUT"

# CC0 textures from Scouser's Free Urban Textures collection and ForKotLow's
# Dirt Ground Seamless Free pack on OpenGameArt.org.
# Keep only the diffuse maps used by the world; skip normals/specular maps.
fetch_texture() {
  local url="$1"
  local filename="$2"
  local output="$3"
  curl -fsSL --retry 3 --connect-timeout 20 "$url" -o "$TMP/$filename"
  test -s "$TMP/$filename"
  convert "$TMP/$filename" -auto-orient -resize '512x512>' -strip -sampling-factor 4:2:0 -quality 88 "$OUT/$output"
  test -s "$OUT/$output"
  identify -format '%f %wx%h %b\n' "$OUT/$output"
}

fetch_texture "https://opengameart.org/sites/default/files/oga-textures/34678/road_asphalt.png" "road_asphalt.png" "road_asphalt.jpg"
fetch_texture "https://opengameart.org/sites/default/files/oga-textures/34678/grass_patchy.png" "grass_patchy.png" "grass_patchy.jpg"
fetch_texture "https://opengameart.org/sites/default/files/dirt_2_2.png" "dirt_2.png" "dirt_ground.jpg"
fetch_texture "https://opengameart.org/sites/default/files/oga-textures/34678/ground_cobblestone4.png" "ground_cobblestone4.png" "sidewalk_cobble.jpg"

echo "Imported optimized CC0 world textures:"
ls -lh "$OUT"
