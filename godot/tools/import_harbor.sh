#!/bin/sh
# import new GLBs in assets/models/harbor with embedded textures kept (Godot reads them as compressed textures in the scene)
G=/tmp/gd/Godot_v4.6.3-stable_linux.x86_64
for f in assets/models/harbor/*.glb; do python3 tools/fix_glb_images.py "$f" >/dev/null; done
timeout 400 $G --headless --path . --import >/dev/null 2>&1
sed -i 's/gltf\/embedded_image_handling=[0-9]/gltf\/embedded_image_handling=3/' assets/models/harbor/*.glb.import
timeout 400 $G --headless --path . --import >/dev/null 2>&1
timeout 400 $G --headless --path . --import >/dev/null 2>&1
