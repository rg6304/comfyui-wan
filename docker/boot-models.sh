#!/bin/bash
set -euo pipefail

# boot-models.sh — DocuGen WAN 2.2 I2V 14B model provisioning for RunPod.
#
# Runs as the container ENTRYPOINT on top of runpod/comfyui:cuda13.0. Downloads
# the 4 WAN models (~30GB, HF repackaged — filenames match WAN_MODEL_DEFAULTS in
# server/src/renderer/WanRenderer.ts) to the persistent /workspace disk if
# missing, then execs the stock /start.sh so ComfyUI/SSH/Jupyter boot normally.
# The workspace disk persists across pod stop/start, so the download runs once.
#
# Uses aria2c (installed in the image) with 16 parallel connections per file —
# a single wget stream measured ~700KB/s on a RunPod pod; aria2 consistently
# reaches 5-20MB/s. Falls back to wget -c if aria2 is somehow absent.

COMFYUI_DIR="/workspace/runpod-slim/ComfyUI"
BAKED_COMFYUI_DIR="/opt/comfyui-baked"
MODELS_DIR="$COMFYUI_DIR/models"
MARKER="$MODELS_DIR/.wan_14b_models_complete"

HF_BASE="https://huggingface.co/Comfy-Org/Wan_2.2_ComfyUI_Repackaged/resolve/main/split_files"
# subdir/name pairs under $MODELS_DIR — diffusion_models for UNETLoader (high/low),
# text_encoders for CLIPLoader type=wan, vae for VAELoader (see wan_i2v_720p.json).
MODELS=(
  "diffusion_models/wan2.2_i2v_high_noise_14B_fp8_scaled.safetensors"
  "diffusion_models/wan2.2_i2v_low_noise_14B_fp8_scaled.safetensors"
  "text_encoders/umt5_xxl_fp8_e4m3fn_scaled.safetensors"
  "vae/wan_2.1_vae.safetensors"
)

download_file() {
  local rel="$1"
  local dest="$2"
  mkdir -p "$(dirname "$dest")"
  echo "[wan-models] Downloading $rel ..."
  if command -v aria2c >/dev/null 2>&1; then
    aria2c -x16 -s16 -c --file-allocation=none --console-log-level=warn --summary-interval=60 \
      -d "$(dirname "$dest")" -o "$(basename "$dest")" "$HF_BASE/$rel"
  else
    echo "[wan-models] aria2c not found — falling back to wget -c"
    wget -q -c --show-progress -O "$dest" "$HF_BASE/$rel"
  fi
}

# First boot: the stock /start.sh only copies the baked ComfyUI when the
# destination does not exist. If we pre-created $COMFYUI_DIR for models, start.sh
# would skip the copy and boot into a half-empty install. Replicate the copy here
# (same destination/version the image expects), then start.sh handles the venv.
if [ ! -d "$COMFYUI_DIR" ]; then
  echo "[wan-models] First boot: copying baked ComfyUI to workspace..."
  mkdir -p "$(dirname "$COMFYUI_DIR")"
  cp -r "$BAKED_COMFYUI_DIR" "$COMFYUI_DIR"
fi

if [ ! -f "$MARKER" ]; then
  echo "[wan-models] Downloading WAN 2.2 I2V 14B models (~30GB) to $MODELS_DIR"
  for rel in "${MODELS[@]}"; do
    dest="$MODELS_DIR/$rel"
    if [ -s "$dest" ]; then
      echo "[wan-models] SKIP $rel (exists)"
      continue
    fi
    download_file "$rel" "$dest"
  done

  # Only mark complete when all four files are non-empty; interrupted runs retry on next boot.
  complete=1
  for rel in "${MODELS[@]}"; do
    [ -s "$MODELS_DIR/$rel" ] || complete=0
  done
  if [ "$complete" = "1" ]; then
    touch "$MARKER"
    echo "[wan-models] All WAN models present."
  else
    echo "[wan-models] WARNING: incomplete download — will retry on next boot" >&2
  fi
else
  echo "[wan-models] WAN models already present (marker found)"
fi

echo "[wan-models] Launching stock ComfyUI start.sh"
exec /start.sh