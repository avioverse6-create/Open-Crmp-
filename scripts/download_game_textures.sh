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
  convert "$TMP/$filename" -auto-orient -resize '2048x2048>' -strip -sampling-factor 4:2:0 -quality 92 "$OUT/$output"
  test -s "$OUT/$output"
  identify -format '%f %wx%h %b\n' "$OUT/$output"
}

fetch_texture "https://opengameart.org/sites/default/files/asphalt_road_2_1.jpg" "asphalt_road_2_1.jpg" "road_asphalt_better.jpg"
fetch_texture "https://opengameart.org/sites/default/files/Sand1_0.png" "Sand1_0.png" "desert_sand.jpg"
fetch_texture "https://opengameart.org/sites/default/files/oga-textures/34678/road_asphalt.png" "road_asphalt.png" "road_asphalt.jpg"
fetch_texture "https://opengameart.org/sites/default/files/oga-textures/34678/grass_patchy.png" "grass_patchy.png" "grass_patchy.jpg"
fetch_texture "https://opengameart.org/sites/default/files/dirt_2_2.png" "dirt_2.png" "dirt_ground.jpg"
fetch_texture "https://opengameart.org/sites/default/files/oga-textures/34678/ground_cobblestone4.png" "ground_cobblestone4.png" "sidewalk_cobble.jpg"


# Higher-detail CC0 Poly Haven source maps. If a mirror/path is unavailable,
# keep the already-downloaded CC0 fallback rather than failing the Android build.
fetch_polyhaven_optional() {
  local url="$1"
  local output="$2"
  if curl -fL --retry 2 --connect-timeout 20 "$url" -o "$TMP/polyhaven.jpg" && test -s "$TMP/polyhaven.jpg"; then
    convert "$TMP/polyhaven.jpg" -auto-orient -resize '2048x2048>' -strip -sampling-factor 4:2:0 -quality 92 "$OUT/$output"
    echo "Imported Poly Haven CC0 2K texture: $output"
  else
    echo "Poly Haven texture unavailable; retaining CC0 fallback: $output"
  fi
}
fetch_polyhaven_optional "https://dl.polyhaven.org/file/ph-assets/Textures/jpg/2k/asphalt_01/asphalt_01_diff_2k.jpg" "road_asphalt_better.jpg"
fetch_polyhaven_optional "https://dl.polyhaven.org/file/ph-assets/Textures/jpg/2k/sand_01/sand_01_diff_2k.jpg" "desert_sand.jpg"

echo "Imported optimized CC0 world textures:"
ls -lh "$OUT"
