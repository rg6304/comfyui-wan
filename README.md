# comfyui-wan — Documentary Studio WAN worker image

RunPod image that runs stock ComfyUI with CUDA 13.0 and provisions the WAN 2.2
models the clip profile of Documentary Studio needs.

## Images

| Image | Base | Hosts |
|---|---|---|
| `ghcr.io/rg6304/comfyui-wan-cu130:<tag>` | `runpod/comfyui:cuda13.0` | Driver >= 570 (RTX PRO 4500 Blackwell, the profile ladder) |
| `ghcr.io/rg6304/comfyui-wan-cu128:<tag>` | `runpod/comfyui:cuda12.8` | Driver 550 (4090-class), built before tag 15 |

The build workflow `.github/workflows/build-wan-image.yml` pushes the `cu130`
tag given by its `tag` input (default `15`) and updates `:latest`.

## Model provisioning (`docker/boot-models.sh`)

`docker/boot-models.sh` runs as the container entrypoint on top of the RunPod
ComfyUI template. It downloads the missing files of the selected set to the
persistent `/workspace` volume (`/workspace/runpod-slim/ComfyUI/models`), then
execs the stock `/start.sh`. The volume persists across pod stop/start, so each
set downloads once.

`WAN_MODEL_SET` selects the set:

| Value | Files | Marker | Size |
|---|---|---|---|
| `5b` (default) | `diffusion_models/wan2.2_ti2v_5B_fp16.safetensors`, `text_encoders/umt5_xxl_fp8_e4m3fn_scaled.safetensors`, `vae/wan2.2_vae.safetensors` | `.wan_5b_models_complete` | ~19 GB |
| `14b` | `diffusion_models/wan2.2_i2v_high_noise_14B_fp8_scaled.safetensors`, `diffusion_models/wan2.2_i2v_low_noise_14B_fp8_scaled.safetensors`, `text_encoders/umt5_xxl_fp8_e4m3fn_scaled.safetensors`, `vae/wan_2.1_vae.safetensors` | `.wan_14b_models_complete` | ~28.6 GB |
| `both` | every file of both sets | both markers | ~47.6 GB |

The `5b` set is what the profile `wan22-ti2v-5b-720p-i2v` uses and what a 50 GB
volume holds together with ComfyUI. A file that already exists in the volume is
never downloaded again; a marker is written only when every file of its set is
present and non-empty, so an interrupted download retries on the next boot. The
14B marker keeps the name earlier images wrote, so a volume provisioned for 14B
stays recognized.

## New volumes

1. Create the network volume (50 GB Standard in the same region as the GPU
   ladder; 80 GB or 100 GB only if the 14B set is wanted beside the 5B set).
2. Create a Pod with the `cu130` image, the volume mounted at `/workspace`,
   `8188/http` published and `WAN_MODEL_SET=5b` (or `both` on a 100 GB volume).
3. On first boot the entrypoint downloads the set and writes its marker; then
   `GET /object_info` must list `UNETLoader`, `CLIPLoader`, `VAELoader`,
   `Wan22ImageToVideoLatent` and `LoadImage`.
4. Stop the Pod. The next Pod on the same volume boots straight into ComfyUI.

## Cleaning a volume

See `scripts/clean-runpod-volume.md` and `scripts/clean-runpod-volume.ps1` in the
Documentary Studio repository: a temporary Pod deletes `wan_2.1_vae.safetensors`
when only the 5B set is kept, `ComfyUI/output/*`, `ComfyUI/input/*`, logs,
caches and `__pycache__`, keeping the 5B set, the nodes and the markers, and
verifies `GET /object_info` afterwards.
