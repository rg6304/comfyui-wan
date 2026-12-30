# Documentary Studio WAN worker image — download-on-first-boot model provisioning
# on top of the official RunPod ComfyUI template (CUDA 13.0).
#
# CUDA 13.0 (not 12.8): the clip profile runs on the RTX PRO 4500 Blackwell hosts
# whose driver is >= 570. A 4090-class host runs driver 550 and needs the cu128
# image (`ghcr.io/rg6304/comfyui-wan-cu128`), which is built from the previous
# Dockerfile; the profile ladder for this image is the one measured on Blackwell.
# Models are NOT baked — boot-models.sh downloads the WAN set the profile needs
# (5B by default, 14B opt-in through WAN_MODEL_SET) to the persistent /workspace
# disk on first boot if missing, then execs the stock /start.sh.
FROM runpod/comfyui:cuda13.0

# aria2 for parallel multi-connection downloads (5-10x faster than wget single stream)
RUN apt-get update && apt-get install -y --no-install-recommends aria2 && rm -rf /var/lib/apt/lists/*

COPY docker/boot-models.sh /opt/wan/boot-models.sh
RUN chmod +x /opt/wan/boot-models.sh

# boot-models.sh provisions the WAN set (WAN_MODEL_SET: 5b default, 14b, both),
# then execs /start.sh (ComfyUI + SSH + Jupyter)
ENTRYPOINT ["/opt/wan/boot-models.sh"]
