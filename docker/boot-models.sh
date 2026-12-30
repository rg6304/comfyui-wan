#!/bin/bash
set -euo pipefail

# boot-models.sh — Documentary Studio WAN 2.2 model provisioning for RunPod.
#
# Runs as the container ENTRYPOINT on top of runpod/comfyui:cuda13.0. Downloads
# the WAN model set the clip profile needs to the persistent /workspace disk if
# missing, then execs the stock /start.sh so ComfyUI/SSH/Jupyter boot normally.
# The workspace disk persists across pod stop/start, so each download runs once.
#
# WAN_MODEL_SET selects the set:
#   5b    (default) the set of the profile `wan22-ti2v-5b-720p-i2v`:
#         diffusion_models/wan2.2_ti2v_5B_fp16.safetensors,
#         text_encoders/umt5_xxl_fp8_e4m3fn_scaled.safetensors and
#         vae/wan2.2_vae.safetensors (~19 GB). This is what a 50 GB volume holds
#         together with ComfyUI.
#   14b   the WAN 2.2 I2V 14B set of the optional profile: both high/low noise
#         14B diffusion models, umt5_xxl and vae/wan_2.1_vae (~28.6 GB extra).
#   both  every file of both sets.
#
# Each set has its own marker, so an interrupted download retries on the next
# boot and a finished set is never downloaded twice. A file that already exists
# in the volume is never downloaded again. The marker name of the 14B set is the
# one earlier images wrote, so a volume provisioned for 14B stays recognized.
# The marker never short-circuits a missing file: a set whose marker exists while
# a file is missing or empty has its marker dropped and the set is downloaded
# again, because a marker can outlive the files it describes (a cleanup that
# removed a leftover 14B file leaves the old marker behind).
#
# Uses aria2c (installed in the image) with 16 parallel connections per file —
# a single wget stream measured ~700KB/s on a RunPod pod; aria2 consistently
# reaches 5-20MB/s. Falls back to wget -c if aria2 is somehow absent.

COMFYUI_DIR="/workspace/runpod-slim/ComfyUI"
BAKED_COMFYUI_DIR="/opt/comfyui-baked"
MODELS_DIR="$COMFYUI_DIR/models"

HF_BASE="https://huggingface.co/Comfy-Org/Wan_2.2_ComfyUI_Repackaged/resolve/main/split_files"

# subdir/name pairs under $MODELS_DIR: diffusion_models for the UNET loader,
# text_encoders for CLIPLoader type=wan, vae for VAELoader.
SET_5B=(
  "diffusion_models/wan2.2_ti2v_5B_fp16.safetensors"
  "text_encoders/umt5_xxl_fp8_e4m3fn_scaled.safetensors"
  "vae/wan2.2_vae.safetensors"
)
SET_14B=(
  "diffusion_models/wan2.2_i2v_high_noise_14B_fp8_scaled.safetensors"
  "diffusion_models/wan2.2_i2v_low_noise_14B_fp8_scaled.safetensors"
  "text_encoders/umt5_xxl_fp8_e4m3fn_scaled.safetensors"
  "vae/wan_2.1_vae.safetensors"
)
MARKER_5B="$MODELS_DIR/.wan_5b_models_complete"
MARKER_14B="$MODELS_DIR/.wan_14b_models_complete"

WAN_MODEL_SET="${WAN_MODEL_SET:-5b}"
case "$WAN_MODEL_SET" in
  5b|14b|both) ;;
  *)
    echo "[wan-models] Unknown WAN_MODEL_SET '$WAN_MODEL_SET' (want 5b, 14b or both)" >&2
    exit 2
    ;;
esac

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

# ensure_set MARKER FILES... downloads every missing file of one set and writes
# its marker only when every file is present and non-empty.
ensure_set() {
  local marker="$1"
  shift
  local files=("$@")
  if [ -f "$marker" ]; then
    local present=1
    for rel in "${files[@]}"; do
      [ -s "$MODELS_DIR/$rel" ] || present=0
    done
    if [ "$present" = "1" ]; then
      echo "[wan-models] $(basename "$marker"): set already present"
      return 0
    fi
    echo "[wan-models] $(basename "$marker") exists but a file is missing: downloading the set again" >&2
    rm -f "$marker"
  fi
  for rel in "${files[@]}"; do
    dest="$MODELS_DIR/$rel"
    if [ -s "$dest" ]; then
      echo "[wan-models] SKIP $rel (exists)"
      continue
    fi
    download_file "$rel" "$dest"
  done
  local complete=1
  for rel in "${files[@]}"; do
    [ -s "$MODELS_DIR/$rel" ] || complete=0
  done
  if [ "$complete" = "1" ]; then
    touch "$marker"
    echo "[wan-models] $(basename "$marker"): all files present"
  else
    echo "[wan-models] WARNING: $(basename "$marker") incomplete — will retry on next boot" >&2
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

case "$WAN_MODEL_SET" in
  5b)   ensure_set "$MARKER_5B" "${SET_5B[@]}" ;;
  14b)  ensure_set "$MARKER_14B" "${SET_14B[@]}" ;;
  both) ensure_set "$MARKER_5B" "${SET_5B[@]}"; ensure_set "$MARKER_14B" "${SET_14B[@]}" ;;
esac

echo "[wan-models] Launching stock ComfyUI start.sh"
exec /start.sh
