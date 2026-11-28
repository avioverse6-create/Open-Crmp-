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
# Asphalt Road Texture Free (ForKotLow) and Sand1 desert tile (LuminousDragonGames) are CC0.
fetch_texture() {
  local url="$1"
  local filename="$2"
  local output="$3"
  curl -fsSL --retry 3 --connect-timeout 20 "$url" -o "$TMP/$filename"
  test -s "$TMP/$filename"
  convert "$TMP/$filename" -auto-orient -resize '1024x1024>' -strip -sampling-factor 4:2:0 -quality 91 "$OUT/$output"
  test -s "$OUT/$output"
  identify -format '%f %wx%h %b\n' "$OUT/$output"
}

fetch_texture "https://opengameart.org/sites/default/files/asphalt_road_2_1.jpg" "asphalt_road_2_1.jpg" "road_asphalt_better.jpg"
fetch_texture "https://opengameart.org/sites/default/files/Sand1_0.png" "Sand1_0.png" "desert_sand.jpg"
fetch_texture "https://opengameart.org/sites/default/files/oga-textures/34678/road_asphalt.png" "road_asphalt.png" "road_asphalt.jpg"
fetch_texture "https://opengameart.org/sites/default/files/oga-textures/34678/grass_patchy.png" "grass_patchy.png" "grass_patchy.jpg"
fetch_texture "https://opengameart.org/sites/default/files/dirt_2_2.png" "dirt_2.png" "dirt_ground.jpg"
fetch_texture "https://opengameart.org/sites/default/files/oga-textures/34678/ground_cobblestone4.png" "ground_cobblestone4.png" "sidewalk_cobble.jpg"

echo "Imported optimized CC0 world textures:"
ls -lh "$OUT"
