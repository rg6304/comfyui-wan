# DocuGen WAN worker image — download-on-first-boot model provisioning on top of
# the official RunPod ComfyUI template (CUDA 13.0).
#
# The base image carries NO WAN models; boot-models.sh downloads the 4 WAN
# weights (~30GB) to the persistent /workspace disk on first boot if missing,
# then execs the stock /start.sh. No models are baked into this image, keeping
# the layer small and the ghcr push fast.
FROM runpod/comfyui:cuda13.0

# aria2 for parallel multi-connection downloads (5-10x faster than wget single stream)
RUN apt-get update && apt-get install -y --no-install-recommends aria2 && rm -rf /var/lib/apt/lists/*

COPY docker/boot-models.sh /opt/wan/boot-models.sh
RUN chmod +x /opt/wan/boot-models.sh

# boot-models.sh provisions WAN models, then execs /start.sh (ComfyUI + SSH + Jupyter)
ENTRYPOINT ["/opt/wan/boot-models.sh"]