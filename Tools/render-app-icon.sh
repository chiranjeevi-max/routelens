#!/bin/bash
# Regenerate RouteLens app icon outputs from Design/AppIcon.icon using ictool.
#
# Outputs:
#   Design/AppIcon-preview.png                              1024x1024 Default rendition
#   App/Resources/Assets.xcassets/Contents.json
#   App/Resources/Assets.xcassets/AccentColor.colorset/Contents.json
#   App/Resources/Assets.xcassets/AppIcon.appiconset/       10 macOS PNGs + Contents.json
#
# Requires Xcode 26+ with Icon Composer (ictool). No network access.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

ICTOOL="${ICTOOL:-/Applications/Xcode.app/Contents/Applications/Icon Composer.app/Contents/Executables/ictool}"
ICON="$ROOT/Design/AppIcon.icon"
PREVIEW="$ROOT/Design/AppIcon-preview.png"
CATALOG="$ROOT/App/Resources/Assets.xcassets"
APPICONSET="$CATALOG/AppIcon.appiconset"
ACCENT="$CATALOG/AccentColor.colorset"

if [ ! -x "$ICTOOL" ]; then
    echo "ictool not found at: $ICTOOL" >&2
    echo "Install Xcode 26+ with Icon Composer, or set ICTOOL to the ictool path." >&2
    exit 1
fi
if [ ! -f "$ICON/icon.json" ]; then
    echo "Icon package not found: $ICON" >&2
    exit 1
fi

mkdir -p "$APPICONSET" "$ACCENT"

render() {
    # $1 = output PNG, $2 = pixel width (= pixel height)
    "$ICTOOL" "$ICON" \
        --export-image \
        --output-file "$1" \
        --platform macOS \
        --rendition Default \
        --width "$2" \
        --height "$2" \
        --scale 1
}

# 1024x1024 preview (Default rendition)
render "$PREVIEW" 1024

# Fallback asset catalog: the 10 macOS app icon sizes rendered from the .icon.
render "$APPICONSET/icon_16x16.png"     16
render "$APPICONSET/icon_16x16@2x.png"  32
render "$APPICONSET/icon_32x32.png"     32
render "$APPICONSET/icon_32x32@2x.png"  64
render "$APPICONSET/icon_128x128.png"   128
render "$APPICONSET/icon_128x128@2x.png" 256
render "$APPICONSET/icon_256x256.png"   256
render "$APPICONSET/icon_256x256@2x.png" 512
render "$APPICONSET/icon_512x512.png"   512
render "$APPICONSET/icon_512x512@2x.png" 1024

cat > "$CATALOG/Contents.json" <<'JSON'
{
  "info" : {
    "author" : "xcode",
    "version" : 1
  }
}
JSON

cat > "$ACCENT/Contents.json" <<'JSON'
{
  "colors" : [
    {
      "color" : {
        "color-space" : "srgb",
        "components" : {
          "alpha" : "1.000",
          "blue" : "1.000",
          "green" : "0.550",
          "red" : "0.200"
        }
      },
      "idiom" : "universal"
    }
  ],
  "info" : {
    "author" : "xcode",
    "version" : 1
  }
}
JSON

cat > "$APPICONSET/Contents.json" <<'JSON'
{
  "images" : [
    {
      "filename" : "icon_16x16.png",
      "idiom" : "mac",
      "scale" : "1x",
      "size" : "16x16"
    },
    {
      "filename" : "icon_16x16@2x.png",
      "idiom" : "mac",
      "scale" : "2x",
      "size" : "16x16"
    },
    {
      "filename" : "icon_32x32.png",
      "idiom" : "mac",
      "scale" : "1x",
      "size" : "32x32"
    },
    {
      "filename" : "icon_32x32@2x.png",
      "idiom" : "mac",
      "scale" : "2x",
      "size" : "32x32"
    },
    {
      "filename" : "icon_128x128.png",
      "idiom" : "mac",
      "scale" : "1x",
      "size" : "128x128"
    },
    {
      "filename" : "icon_128x128@2x.png",
      "idiom" : "mac",
      "scale" : "2x",
      "size" : "128x128"
    },
    {
      "filename" : "icon_256x256.png",
      "idiom" : "mac",
      "scale" : "1x",
      "size" : "256x256"
    },
    {
      "filename" : "icon_256x256@2x.png",
      "idiom" : "mac",
      "scale" : "2x",
      "size" : "256x256"
    },
    {
      "filename" : "icon_512x512.png",
      "idiom" : "mac",
      "scale" : "1x",
      "size" : "512x512"
    },
    {
      "filename" : "icon_512x512@2x.png",
      "idiom" : "mac",
      "scale" : "2x",
      "size" : "512x512"
    }
  ],
  "info" : {
    "author" : "xcode",
    "version" : 1
  }
}
JSON

echo "Wrote $PREVIEW"
echo "Wrote $APPICONSET (10 PNGs + Contents.json)"
echo "Wrote $ACCENT/Contents.json"
